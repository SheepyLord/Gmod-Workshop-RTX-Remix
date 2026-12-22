// nl_fault_host: runs one deployer command with fault injection, for deploy_faults.py (a CTest).
//
//   nl_fault_host <apply|rollback|uninstall|recover> <game root> [--kill-at N | --fail-at N] [--no-links]
//
// --kill-at N ends the process (exit code 99) just before the Nth file-system change, as a crash or a
// power cut at that moment would; --fail-at N makes that change fail with an error instead. Prints
// the outcome, the number of changes made, the error, the report's notes and "still_listed" as one JSON
// line. Exit 0 ok, 1 refused or failed, 2 bad usage or invalid input. Test-only: nlctl has no such switches.
//
// still_listed: names the deployer deleted that were still there when it went on to its next change, or
// at the end. Windows keeps the name of a deleted file while another program (a virus scanner) has it
// open, and the folder it is in with it; the report does not say so.

#include "nl/config.h"
#include "nl/core.h"
#include "nl/deploy.h"
#include "nl/discovery.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/manifest.h"
#include "nl/planner.h"

#include <windows.h>

#include <cstdio>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#ifndef NL_TEST_HOOKS
#error The deployment fault host is a test-only target
#endif

namespace {

int usage() {
  std::fputs("usage: nl_fault_host <apply|rollback|uninstall|recover> <game root> [--kill-at N | --fail-at N] [--no-links]\n", stderr);
  return 2;
}

// The real file system. Remembers the last name deleted through the deployer's own handle.
class Deleting final : public nl::fs::FileSystem {
 public:
  using Path = nl::fs::Path;
  void create_directory(const Path& dir) override { real_.create_directory(dir); }
  void remove_directory(const Path& dir) override { real_.remove_directory(dir); }
  void remove_file(const Path& file) override { real_.remove_file(file); }
  void move(const Path& from, const Path& to, bool replace) override { real_.move(from, to, replace); }
  std::unique_ptr<nl::fs::Writer> create_file(const Path& file) override { return real_.create_file(file); }
  std::unique_ptr<nl::fs::Writer> create_staged_file(const Path& file) override { return real_.create_staged_file(file); }
  void link(const Path& existing, const Path& link) override { real_.link(existing, link); }
  void erase(nl::fs::StableFile& file, nl::fs::Parents& parents, bool disposable) override {
    real_.erase(file, parents, disposable);
    last_ = file.path();
  }
  // Called once the deployer has closed the handle it deleted the last name through. Windows refuses any access to a
  // name that only waits for another program's handle (error 5); a name that is gone is not found.
  void look() {
    const Path name = std::exchange(last_, {});
    if (name.empty() || (GetFileAttributesW(nl::fs::long_path(name).c_str()) == INVALID_FILE_ATTRIBUTES &&
                         (GetLastError() == ERROR_FILE_NOT_FOUND || GetLastError() == ERROR_PATH_NOT_FOUND))) return;
    still_listed.push_back(nl::fs::utf8(name));
  }
  std::vector<std::string> still_listed;

 private:
  nl::fs::FileSystem& real_ = nl::fs::win32();
  Path last_;
};

std::string array(const std::vector<std::string>& items) {
  std::string out;
  for (const auto& item : items) out += (out.empty() ? "" : ", ") + nl::json::quote(item);
  return "[" + out + "]";
}

}  // namespace

int wmain(int argc, wchar_t** argv) {
  std::vector<std::wstring> args(argv + 1, argv + argc);
  const bool no_links = std::erase(args, std::wstring(L"--no-links")) != 0;
  std::vector<std::uint64_t> link_steps;
  std::optional<std::uint64_t> kill_at;
  std::optional<std::uint64_t> fail_at;
  for (std::size_t i = 0; i + 1 < args.size();) {
    if (args[i] == L"--kill-at" || args[i] == L"--fail-at") {
      (args[i] == L"--kill-at" ? kill_at : fail_at) = std::stoull(args[i + 1]);
      args.erase(args.begin() + static_cast<std::ptrdiff_t>(i), args.begin() + static_cast<std::ptrdiff_t>(i) + 2);
    } else {
      ++i;
    }
  }
  if (args.size() != 2) return usage();
  const std::filesystem::path root(args[1]);
  Deleting real;
  nl::fs::Counting disk(real, [&](std::uint64_t change, std::string_view what) {
    real.look();
    if (kill_at && change == *kill_at) {
      std::fflush(stdout);
      TerminateProcess(GetCurrentProcess(), 99);
    }
    if (fail_at && change == *fail_at) {
      throw nl::fs::Error("injected failure before change " + std::to_string(change) + " (" + std::string(what) + ")", 0);
    }
    if (what == "link") {
      link_steps.push_back(change);
      if (no_links) throw nl::fs::Error("test volume refused a hard link", ERROR_NOT_SUPPORTED);
    }
  });
  nl::deploy::Options options;
  options.filesystem = &disk;
  options.allow_running_game = true;  // no game runs from the scratch folders this is used on; saves a process scan per run
  try {
    nl::deploy::Report report;
    if (args[0] == L"apply") {
      const nl::config::Config config = nl::config::load(root);
      const auto env = nl::discovery::environment_for(root, root / "no-steam");
      report = nl::deploy::apply(root, nl::planner::consider(nl::discovery::discover(config, env)), config,
                                 *nl::manifest::parse_version(nl::version()), options);
    } else if (args[0] == L"rollback") {
      report = nl::deploy::rollback(root, options);
    } else if (args[0] == L"uninstall") {
      report = nl::deploy::uninstall(root, options);
    } else if (args[0] == L"recover") {
      report = nl::deploy::recover(root, options);
    } else {
      return usage();
    }
    real.look();
    std::string links;
    for (const auto n : link_steps) links += (links.empty() ? "" : ",") + std::to_string(n);
    const std::string line = "{\"outcome\": " + nl::json::quote(report.outcome) + ", \"operations\": " +
                             std::to_string(disk.operations()) + ", \"link_steps\":[" + links +
                             "], \"error\": " + nl::json::quote(report.error) + ", \"notes\": " +
                             array(report.notes) + ", \"still_listed\": " + array(real.still_listed) + "}\n";
    std::fwrite(line.data(), 1, line.size(), stdout);
    return report.ok() ? 0 : 1;
  } catch (const std::exception& e) {
    std::fprintf(stderr, "error: %s\n", e.what());
    return 2;
  }
}
