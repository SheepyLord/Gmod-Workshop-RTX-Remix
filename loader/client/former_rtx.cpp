#include "former_rtx.h"
#include "catalog.h"
#include "nl/fs.h"
#include "nl/game.h"
#include "nl/json.h"
#include "nl/paths.h"
#include <windows.h>
#include <tlhelp32.h>

namespace nl::client {
namespace {
constexpr std::string_view kLock = "native-loader/lock";
constexpr std::string_view kWhy =
    "Files the RTX package (gmod-rtx-remix) found at its add-on and garrysmod/lua/bin paths when it was deployed, "
    "such as an earlier RTX installation. The loader kept them to put back, or left them in place, when the package "
    "goes; without the RTX runtime their Lua fails, so they are kept here instead and uninstalling RTX leaves the "
    "game without them (ADR 0188). To use one again, move it back to its path below the game folder.";

bool below(std::string_view folded, std::string_view prefix) {
  return folded.size() > prefix.size() && folded.compare(0, prefix.size(), prefix) == 0;
}

// The deployer's exclusive handle on native-loader/lock (deploy.cpp's Lock): no deployment runs while it is held.
// A program that only reads the file, such as a virus scanner in the moment after the last deployment closed it, is
// not taken for a deployment (kLockSharing).
class Lock {
 public:
  explicit Lock(const std::filesystem::path& file)
      : handle_(CreateFileW(fs::long_path(file).c_str(), GENERIC_READ | GENERIC_WRITE, kLockSharing, nullptr,
                            OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr)),
        error_(handle_ == INVALID_HANDLE_VALUE ? GetLastError() : 0) {}
  ~Lock() {
    if (handle_ != INVALID_HANDLE_VALUE) CloseHandle(handle_);
  }
  Lock(const Lock&) = delete;
  Lock& operator=(const Lock&) = delete;
  bool held() const { return handle_ != INVALID_HANDLE_VALUE; }
  unsigned long error() const { return error_; }

 private:
  HANDLE handle_;
  unsigned long error_;
};

// Makes every missing folder of `relative` below `root`; each one that is there must be an ordinary folder.
void make_folders(const std::filesystem::path& root, const std::string& relative) {
  fs::refuse_links(root, relative);
  for (std::size_t at = 0;;) {
    const auto slash = relative.find('/', at);
    const std::string part = relative.substr(0, slash);
    const auto path = fs::join(root, part);
    const auto found = fs::stat(path);
    if (!found.exists) fs::win32().create_directory(path);
    else if (!found.directory || found.link) throw fs::Error(part + " is not an ordinary folder", 0);
    if (slash == std::string::npos) return;
    at = slash + 1;
  }
}

struct Move {
  std::string from;             // relative to the root
  const journal::File* record;  // what the journal says about the file
};

// Where move_all puts files, and what its index.json says about them.
struct Area {
  std::string_view folder;  // relative to the root: kFormerRtx or kInUse
  std::string_view why;     // the index's explanation
  std::string_view what;    // the files, in a note: "the former RTX files"
  std::string_view was;     // each file's "was"; empty: "adopted" or "original" from its record
};
constexpr Area kFormer{kFormerRtx, kWhy, "the former RTX files", ""};
constexpr std::string_view kWhyInUse =
    "Files of the RTX package (gmod-rtx-remix) that Garry's Mod held open when it removed RTX after the native "
    "loader (bin/win64/winmm.dll) was gone: Windows does not delete a file a running program has loaded, but lets it "
    "be moved (ADR 0206). Nothing loads them from here; delete this folder whenever you like.";
constexpr Area kHeld{kInUse, kWhyInUse, "the files the game holds open", "in use"};

// Moves each file to <area>/<stamp>/<record path> under the deployer's lock, with an index.json.
Archived move_all(const std::filesystem::path& root, const std::vector<Move>& moves, std::string_view stamp,
                  Archived out, const Area& area = kFormer) {
  if (moves.empty()) return out;
  const Lock lock(fs::join(root, kLock));
  if (!lock.held()) {
    out.notes.push_back(lock.error() == ERROR_SHARING_VIOLATION
                            ? "another deployment holds native-loader/lock; " + std::string(area.what) + " move later"
                            : "cannot open native-loader/lock (Windows error " + std::to_string(lock.error()) + "); " +
                                  std::string(area.what) + " move later");
    return out;
  }
  const std::string base = std::string(area.folder) + "/" + std::string(stamp);
  std::string folder = base;
  for (unsigned n = 2; fs::stat(fs::join(root, folder)).exists; ++n) {
    if (n > 99) throw fs::Error("no free folder for " + base, 0);
    folder = base + "-" + std::to_string(n);
  }
  std::string index;
  for (const Move& move : moves) {
    const std::string to = folder + "/" + move.record->path;
    try {
      make_folders(root, to.substr(0, to.rfind('/')));
      fs::refuse_links(root, to);
      fs::win32().move(fs::join(root, move.from), fs::join(root, to), false);
      ++out.moved;
      const std::string_view was = !area.was.empty() ? area.was : move.record->adopted ? "adopted" : "original";
      index += std::string(index.empty() ? "\n    " : ",\n    ") + "{\"path\": " + json::quote(move.record->path) +
               ", \"size\": " + std::to_string(move.record->size) + ", \"sha256\": " + json::quote(move.record->sha256) +
               ", \"was\": " + json::quote(was) + "}";
    } catch (const fs::Error& error) {
      out.notes.push_back(move.from + ": could not be moved (" + error.what() + "); an uninstall would leave it");
    }
  }
  if (!out.moved) return out;
  out.folder = folder;
  const std::string text =
      "{\n  \"schema\": 1,\n  \"why\": " + json::quote(area.why) + ",\n  \"files\": [" + index + "\n  ]\n}\n";
  try {
    fs::write_atomic(fs::win32(), fs::join(root, folder + "/index.json"), text);
  } catch (const fs::Error& error) {
    out.notes.push_back(folder + "/index.json: not written (" + error.what() + ")");
  }
  return out;
}
}  // namespace

bool former_rtx(const journal::File& file) {
  if (file.package != kPackage || !paths::is_safe(file.path)) return false;
  const std::string path = paths::fold(file.path);
  return below(path, "garrysmod/addons/") || below(path, "garrysmod/lua/bin/");
}

Archived archive_former_rtx(const std::filesystem::path& root, const journal::Journal& journal, std::string_view stamp) {
  Archived out;
  std::vector<Move> moves;
  for (const auto& original : journal.originals) {
    if (!former_rtx(original)) continue;
    const std::string kept = std::string(journal::kOriginals) + "/" + original.path;
    try {
      fs::refuse_links(root, kept);
      const auto file = fs::stat(fs::join(root, kept));
      if (!file.exists) continue;  // moved already, or put back
      if (file.directory || file.size != original.size) {
        out.notes.push_back(kept + ": not the recorded original any more, so it stays (the loader does not put it back either)");
        continue;
      }
      moves.push_back({kept, &original});
    } catch (const fs::Error& error) {
      out.notes.push_back(kept + ": stays where it is (" + error.what() + ")");
    }
  }
  return move_all(root, moves, stamp, std::move(out));
}

Archived release_adopted(const std::filesystem::path& root, const journal::Journal& journal, std::string_view stamp) {
  Archived out;
  if (!journal.current || journal.pending) return out;
  std::vector<Move> moves;
  for (const auto& file : journal.current->files) {
    if (!file.adopted || !former_rtx(file)) continue;
    try {
      fs::refuse_links(root, file.path);
      const auto found = fs::stat(fs::join(root, file.path));
      if (!found.exists) continue;  // gone already: the next deployment installs the package's copy
      if (found.directory || found.size != file.size || found.mtime != file.mtime) {
        out.notes.push_back(file.path + ": changed since the loader found it, so it stays");
        continue;
      }
      moves.push_back({file.path, &file});
    } catch (const fs::Error& error) {
      out.notes.push_back(file.path + ": stays where it is (" + error.what() + ")");
    }
  }
  return move_all(root, moves, stamp, std::move(out));
}

Archived set_aside_in_use(const std::filesystem::path& root, const std::vector<journal::File>& files,
                          std::string_view stamp) {
  Archived out;
  std::vector<Move> moves;
  for (const auto& file : files) {
    if (file.package != kPackage || !paths::is_safe(file.path)) continue;
    try {
      fs::refuse_links(root, file.path);
      const auto found = fs::stat(fs::join(root, file.path));
      if (!found.exists) continue;  // deleted after all
      if (found.directory || found.size != file.size || found.mtime != file.mtime) {
        out.notes.push_back(file.path + ": changed since the loader placed it, so it stays");
        continue;
      }
      moves.push_back({file.path, &file});
    } catch (const fs::Error& error) {
      out.notes.push_back(file.path + ": stays where it is (" + error.what() + ")");
    }
  }
  return move_all(root, moves, stamp, std::move(out), kHeld);
}

std::optional<ProcessList> list_processes() {
  const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return std::nullopt;
  ProcessList listed;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  for (BOOL more = Process32FirstW(snapshot, &entry); more; more = Process32NextW(snapshot, &entry)) {
    listed.parents[entry.th32ProcessID] = entry.th32ParentProcessID;
    if (game::is_game_process_name(entry.szExeFile)) listed.games.push_back(entry.th32ProcessID);
  }
  CloseHandle(snapshot);
  return listed;
}

void* open_listed(unsigned long pid, bool& ended) {
  const HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  ended = !process && GetLastError() == ERROR_INVALID_PARAMETER;  // no process has this id any more
  return process;
}

bool another_game_running(const std::filesystem::path& root) {
  const auto listed = list_processes();
  return !listed || another_game_running(root, *listed);  // cannot tell: assume one does
}

bool another_game_running(const std::filesystem::path& root, const ProcessList& listed) {
  const DWORD self = GetCurrentProcessId();
  const auto parent = listed.parents.find(self);
  for (const DWORD pid : listed.games) {
    if (pid == self) continue;
    bool ended = false;
    const HANDLE process = open_listed(pid, ended);
    if (ended) continue;
    if (!process) return true;  // a game whose folder cannot be read may be this one
    wchar_t path[32768];
    DWORD size = static_cast<DWORD>(std::size(path));
    const bool read = QueryFullProcessImageNameW(process, 0, path, &size) != FALSE;
    CloseHandle(process);
    if (!read) continue;
    const std::wstring_view image(path, size);
    // In either layout (ADR 0308): bin\win64\gmod.exe, or gmod_win64.exe in the game folder. The 32-bit
    // gmod.exe of the game folder counts too, as the main branches' 32-bit game: not when it is this game's
    // own parent, the x86-64 branch's launcher.
    if (game::layout_of_image(root, image) != game::Layout::none) return true;
    if (game::is_root_gmod(root, image) && !(parent != listed.parents.end() && parent->second == pid)) return true;
  }
  return false;
}
}  // namespace nl::client
