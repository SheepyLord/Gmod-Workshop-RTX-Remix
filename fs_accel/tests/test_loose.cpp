// A: the paths the cache answers for, its verdicts against the real file system on generated trees, the hook bodies
// (answered without the next function; passed through; writes drop a folder), and the watcher.
#include "fs_accel.h"
#include "nl_test.h"

#include <windows.h>
#include <winioctl.h>

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <fstream>
#include <thread>

namespace {
using nl::fs_accel::LooseCache;
using nl::fs_accel::PathBuffer;
using nl::fs_accel::Verdict;

void touch(const std::filesystem::path& file) {
  std::filesystem::create_directories(file.parent_path());
  std::ofstream(file) << "x";
}

// garrysmod\addons\{alpha, beta, mmdhl_gamma}, a top-level file, no workshop folder.
std::filesystem::path make_tree(const char* name) {
  const auto root = nl::test::scratch_dir(name);
  const auto gm = root / "garrysmod";
  touch(gm / "addons" / "alpha" / "materials" / "models" / "gun.vmt");
  touch(gm / "addons" / "alpha" / "lua" / "autorun" / "alpha.lua");
  touch(gm / "addons" / "alpha" / "readme.txt");
  touch(gm / "addons" / "Beta" / "lua" / "beta" / "Init.lua");
  touch(gm / "addons" / "mmdhl_gamma" / "models" / "x.mdl");
  touch(gm / "addons" / "loose.gma");
  return gm;
}

std::string narrow(const std::wstring& text) {
  std::string out;
  for (const wchar_t c : text) out.push_back(static_cast<char>(c));
  return out;
}

Verdict verdict_of(LooseCache& cache, const std::string& path) {
  PathBuffer buffer;
  if (!nl::fs_accel::normalize(std::string_view(path), buffer)) return Verdict::Pass;
  return cache.lookup(buffer.view());
}

// What Windows says about a path: 0 when it exists, else the error.
DWORD windows_error(const std::string& path) {
  WIN32_FILE_ATTRIBUTE_DATA data{};
  if (GetFileAttributesExA(path.c_str(), GetFileExInfoStandard, &data)) return 0;
  return GetLastError();
}

// What Windows says when the game opens a path for reading: 0 when it opens, else the error.
DWORD open_error(const std::string& path) {
  const HANDLE file = CreateFileA(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
  if (file != INVALID_HANDLE_VALUE) {
    CloseHandle(file);
    return 0;
  }
  return GetLastError();
}

// A junction made as a player makes one (cmd's mklink /J, no rights needed).
bool make_junction(const std::filesystem::path& link, const std::filesystem::path& target) {
  std::wstring command = L"cmd.exe /c mklink /J \"" + link.wstring() + L"\" \"" + target.wstring() + L"\" >nul";
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION child{};
  if (!CreateProcessW(nullptr, command.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, nullptr, &startup, &child)) {
    return false;
  }
  WaitForSingleObject(child.hProcess, 10000);
  DWORD code = 1;
  GetExitCodeProcess(child.hProcess, &code);
  CloseHandle(child.hThread);
  CloseHandle(child.hProcess);
  return code == 0 && (GetFileAttributesW(link.c_str()) & FILE_ATTRIBUTE_REPARSE_POINT) != 0;
}

// garrysmod\addons with links (ADR 0239): "linked" (a junction to targets\real), "broken_near" (to targets\gone),
// "broken_far" (to targets\nothing\deeper\gone), "symlinked" (a directory symbolic link to targets\real, where this
// account may make one) and a plain "mmdhl_gamma".
struct LinkTree {
  std::filesystem::path gm;
  std::filesystem::path targets;
  bool symlink = false;
};
LinkTree make_link_tree(const char* name) {
  LinkTree tree;
  const auto root = nl::test::scratch_dir(name);
  tree.gm = root / "garrysmod";
  tree.targets = root / "targets";
  touch(tree.gm / "addons" / "alpha" / "lua" / "autorun" / "alpha.lua");
  touch(tree.gm / "addons" / "mmdhl_gamma" / "data_static" / "mmdhl" / "files" / "a.dat");
  touch(tree.targets / "real" / "materials" / "models" / "gun.vmt");
  touch(tree.targets / "real" / "lua" / "autorun" / "real.lua");
  std::filesystem::create_directories(tree.targets / "other");
  REQUIRE(make_junction(tree.gm / "addons" / "linked", tree.targets / "real"));
  REQUIRE(make_junction(tree.gm / "addons" / "broken_near", tree.targets / "gone"));
  REQUIRE(make_junction(tree.gm / "addons" / "broken_far", tree.targets / "nothing" / "deeper" / "gone"));
  tree.symlink = CreateSymbolicLinkW((tree.gm / "addons" / "symlinked").c_str(), (tree.targets / "real").c_str(),
                                     SYMBOLIC_LINK_FLAG_DIRECTORY | SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE) != FALSE;
  if (!tree.symlink) std::fprintf(stderr, "  (no directory symbolic link: this account may not make one)\n");
  return tree;
}
}  // namespace

TEST_CASE("fs_accel paths: what may be answered") {
  PathBuffer out;
  REQUIRE(nl::fs_accel::normalize(std::string_view("H:/Steam/GarrysMod/garrysmod/addons/X/Materials/a.VMT"), out));
  CHECK(out.view() == "h:\\steam\\garrysmod\\garrysmod\\addons\\x\\materials\\a.vmt");
  CHECK(nl::fs_accel::normalize(std::wstring_view(L"C:\\a\\b.txt"), out));
  CHECK(out.view() == "c:\\a\\b.txt");
  const char* refused[] = {
      "\\\\?\\C:\\a\\b.txt", "\\\\server\\share\\a.txt", "a\\relative.txt", "C:relative.txt", "C:\\a\\..\\b.txt",
      "C:\\a\\.\\b.txt",     "C:\\a\\\\b.txt",          "C:\\a\\b\\",        "C:\\a\\b.txt:stream", "C:\\a\\*.txt",
      "C:\\a\\b?.txt",       "C:\\a\\b.txt.",          "C:\\a\\b.txt ",     "C:\\a\\PROGRA~1\\b.txt", "C:\\a\\con.txt",
      "C:\\a\\COM1",         "C:\\a\\lpt9.log",        "C:\\a\\nul",        "C:\\a\\b<c.txt",
  };
  for (const char* path : refused) {
    if (nl::fs_accel::normalize(std::string_view(path), out)) {
      std::fprintf(stderr, "  accepted: %s\n", path);
      CHECK(false);
    }
  }
  CHECK(!nl::fs_accel::normalize(std::wstring_view(L"C:\\a\\caf\u00e9.txt"), out));  // not ASCII
  CHECK(!nl::fs_accel::normalize(std::string_view("C:\\a\\caf\xc3\xa9.txt"), out));
  CHECK(!nl::fs_accel::normalize(std::string_view(std::string(300, 'a')), out));  // too long
  CHECK(nl::fs_accel::normalize(std::string_view("C:\\a\\comet.txt"), out));         // not a device
  CHECK(nl::fs_accel::normalize(std::string_view("C:\\a\\com10.txt"), out));
  CHECK(nl::fs_accel::normalize(std::string_view("C:\\a\\x~y.txt"), out));
}

TEST_CASE("fs_accel wildcards: GMod's '*' and '?'") {
  using nl::fs_accel::wildcard_match;
  CHECK(wildcard_match("*", "anything"));
  CHECK(wildcard_match("*", ""));
  CHECK(wildcard_match("*.lua", "init.lua"));
  CHECK(!wildcard_match("*.lua", "init.lua.bak"));
  CHECK(wildcard_match("a?c", "abc"));
  CHECK(!wildcard_match("a?c", "ac"));
  CHECK(wildcard_match("*a*b*", "xxaxxbxx"));
  CHECK(!wildcard_match("materials", "materialsx"));
  CHECK(wildcard_match("", ""));
  CHECK(!wildcard_match("", "x"));
}

TEST_CASE("fs_accel cache: verdicts agree with Windows on a generated tree") {
  const auto gm = make_tree("fs_accel_verdicts");
  LooseCache cache;
  nl::fs_accel::Counters counters;
  std::string reason;
  REQUIRE(cache.init(gm.wstring(), &counters, &reason));
  // alpha, beta, the Model Hotloader's mmdhl_gamma (a character pack, cached since ADR 0239) and the missing
  // workshop folder.
  const auto keys = cache.keys();
  CHECK(keys.size() == 4);
  CHECK(std::find(keys.begin(), keys.end(), "addons\\mmdhl_gamma") != keys.end());
  CHECK(std::find(keys.begin(), keys.end(), "workshop") != keys.end());
  const std::string base = narrow(gm.wstring());
  const char* relative[] = {
      "addons\\alpha\\materials\\models\\gun.vmt",  // exists
      "addons\\ALPHA\\Materials\\Models\\GUN.vmt",  // exists, other case
      "addons/alpha/materials/models/gun.vmt",      // exists, other slashes
      "addons\\alpha\\materials\\models\\gone.vmt", // a missing file
      "addons\\alpha\\materials\\other\\gone.vmt",  // a missing folder
      "addons\\alpha\\nothing\\deep\\gone.vmt",     // a missing folder higher up
      "addons\\alpha\\readme.txt\\inside.txt",      // a file used as a folder: passed on
      "addons\\alpha",                              // the folder itself
      "addons\\beta\\lua\\beta\\init.lua",          // exists (named Beta, Init.lua on disk)
      "addons\\beta\\lua\\beta\\other.lua",         // missing
      "addons\\mmdhl_gamma\\models\\gone.mdl",      // a character pack: cached
      "addons\\mmdhl_gamma\\models\\x.mdl",         // exists
      "addons\\unknown\\x.txt",                     // no such add-on folder: passed on
      "workshop\\materials\\x.vmt",                 // the workshop folder does not exist
      "workshop",                                   // itself
      "materials\\x.vmt",                           // garrysmod itself: not cached
  };
  for (const char* rel : relative) {
    const std::string path = base + "\\" + rel;
    const Verdict verdict = verdict_of(cache, path);
    const DWORD error = windows_error(path);
    if (verdict == Verdict::MissingFile) {
      if (error != ERROR_FILE_NOT_FOUND) std::fprintf(stderr, "  %s: Windows says %lu\n", rel, error);
      CHECK(error == ERROR_FILE_NOT_FOUND);
    } else if (verdict == Verdict::MissingPath) {
      if (error != ERROR_PATH_NOT_FOUND) std::fprintf(stderr, "  %s: Windows says %lu\n", rel, error);
      CHECK(error == ERROR_PATH_NOT_FOUND);
    }
  }
  CHECK(verdict_of(cache, base + "\\addons\\alpha\\materials\\models\\gone.vmt") == Verdict::MissingFile);
  CHECK(verdict_of(cache, base + "\\addons\\alpha\\materials\\other\\gone.vmt") == Verdict::MissingPath);
  CHECK(verdict_of(cache, base + "\\addons\\alpha\\materials\\models\\gun.vmt") == Verdict::Pass);
  CHECK(verdict_of(cache, base + "\\addons\\mmdhl_gamma\\models\\gone.mdl") == Verdict::MissingFile);
  CHECK(verdict_of(cache, base + "\\addons\\mmdhl_gamma\\models\\x.mdl") == Verdict::Pass);
  CHECK(verdict_of(cache, base + "\\workshop\\materials\\x.vmt") == Verdict::MissingPath);
  CHECK(verdict_of(cache, base + "\\workshop") == Verdict::MissingFile);
  CHECK(verdict_of(cache, base + "\\addons\\alpha\\readme.txt\\inside.txt") == Verdict::Pass);
  CHECK(counters.listed.load() >= 3);
  // A dropped folder answers nothing.
  PathBuffer gone;
  REQUIRE(nl::fs_accel::normalize(std::string_view(base + "\\addons\\alpha\\x.txt"), gone));
  cache.drop_path(gone.view());
  CHECK(verdict_of(cache, base + "\\addons\\alpha\\materials\\models\\gone.vmt") == Verdict::Pass);
  CHECK(counters.dropped.load() == 1);
  CHECK(verdict_of(cache, base + "\\addons\\beta\\lua\\beta\\other.lua") == Verdict::MissingFile);
}

TEST_CASE("fs_accel cache: a folder with a name Windows could fold differently passes") {
  const auto gm = make_tree("fs_accel_unsafe");
  touch(gm / "addons" / "alpha" / "materials" / L"\u017fign.vmt");  // LATIN SMALL LETTER LONG S
  LooseCache cache;
  std::string reason;
  REQUIRE(cache.init(gm.wstring(), nullptr, &reason));
  const std::string base = narrow(gm.wstring());
  CHECK(verdict_of(cache, base + "\\addons\\alpha\\materials\\sign.vmt") == Verdict::Pass);
  CHECK(verdict_of(cache, base + "\\addons\\alpha\\lua\\gone.lua") == Verdict::MissingFile);
}

TEST_CASE("fs_accel cache: links and junctions agree with Windows (ADR 0239)") {
  const LinkTree tree = make_link_tree("fs_accel_links");
  LooseCache cache;
  nl::fs_accel::Counters counters;
  std::string reason;
  REQUIRE(cache.init(tree.gm.wstring(), &counters, &reason));
  const auto keys = cache.keys();
  const auto cached = [&](const char* key) { return std::find(keys.begin(), keys.end(), key) != keys.end(); };
  CHECK(cached("addons\\linked"));
  CHECK(cached("addons\\broken_near"));
  CHECK(cached("addons\\broken_far"));
  CHECK(cached("addons\\mmdhl_gamma"));
  CHECK(!tree.symlink || cached("addons\\symlinked"));
  CHECK(counters.links.load() == (tree.symlink ? 4u : 3u));
  // Each link's watch: the target with its subtree, or where a missing target would appear, its own entries.
  for (const auto& watch : cache.link_watches()) {
    if (watch.key == "addons\\linked" || watch.key == "addons\\symlinked") {
      CHECK(watch.subtree);
      CHECK(!watch.missing);
    } else if (watch.key == "addons\\broken_near") {
      CHECK(watch.missing);
      CHECK(!watch.subtree);
      CHECK(std::filesystem::equivalent(watch.watch, tree.targets));
    } else if (watch.key == "addons\\broken_far") {
      CHECK(watch.missing);
      CHECK(std::filesystem::equivalent(watch.watch, tree.targets));  // targets\nothing does not exist either
    }
  }
  const std::string base = narrow(tree.gm.wstring());
  std::vector<std::string> relative = {
      "addons\\linked\\materials\\models\\gun.vmt",    // exists, through the junction
      "addons\\linked\\materials\\models\\gone.vmt",   // a missing file
      "addons\\linked\\materials\\other\\gone.vmt",    // a missing folder
      "addons\\linked\\nothing\\deep\\gone.lua",       // a missing folder higher up
      "addons\\linked",                                // the junction itself
      "addons\\broken_near",                           // a junction whose target is missing: it exists itself
      "addons\\broken_near\\x.vmt",                    // through it
      "addons\\broken_near\\materials\\x.vmt",
      "addons\\broken_far",
      "addons\\broken_far\\lua\\autorun\\x.lua",
      "addons\\mmdhl_gamma\\data_static\\mmdhl\\files\\a.dat",
      "addons\\mmdhl_gamma\\data_static\\mmdhl\\files\\b.dat",
  };
  if (tree.symlink) {
    relative.push_back("addons\\symlinked\\lua\\autorun\\real.lua");
    relative.push_back("addons\\symlinked\\lua\\autorun\\gone.lua");
    relative.push_back("addons\\symlinked\\gone\\gone.lua");
  }
  int answered = 0;
  for (const auto& rel : relative) {
    const std::string path = base + "\\" + rel;
    const Verdict verdict = verdict_of(cache, path);
    const DWORD attributes = windows_error(path);
    const DWORD open = open_error(path);
    if (verdict == Verdict::Pass) continue;
    ++answered;
    const DWORD expected = verdict == Verdict::MissingFile ? ERROR_FILE_NOT_FOUND : ERROR_PATH_NOT_FOUND;
    if (attributes != expected || open != expected) {
      std::fprintf(stderr, "  %s: the cache says %lu, Windows %lu (attributes) and %lu (open)\n", rel.c_str(), expected,
                   attributes, open);
    }
    CHECK(attributes == expected);
    CHECK(open == expected);
  }
  CHECK(answered >= (tree.symlink ? 9 : 7));
  CHECK(verdict_of(cache, base + "\\addons\\linked\\materials\\models\\gone.vmt") == Verdict::MissingFile);
  CHECK(verdict_of(cache, base + "\\addons\\linked\\materials\\models\\gun.vmt") == Verdict::Pass);
  CHECK(verdict_of(cache, base + "\\addons\\broken_near") == Verdict::Pass);
  CHECK(verdict_of(cache, base + "\\addons\\broken_near\\x.vmt") == Verdict::MissingPath);
  CHECK(verdict_of(cache, base + "\\addons\\broken_far\\lua\\autorun\\x.lua") == Verdict::MissingPath);
  // A dropped link answers nothing, and the count of links follows.
  cache.drop_key("addons\\linked");
  CHECK(verdict_of(cache, base + "\\addons\\linked\\materials\\models\\gone.vmt") == Verdict::Pass);
  CHECK(counters.links.load() == (tree.symlink ? 3u : 2u));
}

TEST_CASE("fs_accel cache: links that are not cached") {
  const auto root = nl::test::scratch_dir("fs_accel_links_not");
  const auto gm = root / "garrysmod";
  touch(gm / "addons" / "alpha" / "lua" / "autorun" / "alpha.lua");
  touch(root / "afile.txt");
  // A junction to a file is not a folder: not cached (mklink /J refuses a file, so a directory link is tried).
  const bool file_link = CreateSymbolicLinkW((gm / "addons" / "tofile").c_str(), (root / "afile.txt").c_str(),
                                             SYMBOLIC_LINK_FLAG_DIRECTORY | SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE) != FALSE;
  // A junction to a missing target under a path whose first missing part's parent is a file: Windows answers
  // something else there, so it is not cached.
  REQUIRE(make_junction(gm / "addons" / "underfile", root / "afile.txt" / "inside"));
  LooseCache cache;
  std::string reason;
  REQUIRE(cache.init(gm.wstring(), nullptr, &reason));
  const auto keys = cache.keys();
  CHECK(std::find(keys.begin(), keys.end(), "addons\\underfile") == keys.end());
  CHECK(!file_link || std::find(keys.begin(), keys.end(), "addons\\tofile") == keys.end());
  CHECK(std::find(keys.begin(), keys.end(), "addons\\alpha") != keys.end());
}

namespace {
int g_next_calls = 0;
void* __stdcall next_create_a(const char*, unsigned long, unsigned long, void*, unsigned long, unsigned long, void*) {
  ++g_next_calls;
  SetLastError(ERROR_ACCESS_DENIED);
  return INVALID_HANDLE_VALUE;
}
void* __stdcall next_create_w(const wchar_t*, unsigned long, unsigned long, void*, unsigned long, unsigned long, void*) {
  ++g_next_calls;
  SetLastError(ERROR_ACCESS_DENIED);
  return INVALID_HANDLE_VALUE;
}
int __stdcall next_attributes_a(const char*, int, void*) {
  ++g_next_calls;
  return TRUE;
}
int __stdcall next_attributes_w(const wchar_t*, int, void*) {
  ++g_next_calls;
  return TRUE;
}
}  // namespace

TEST_CASE("fs_accel hooks: misses answered without Windows, the rest passed on, writes drop the folder") {
  namespace t = nl::fs_accel::testing;
  const auto gm = make_tree("fs_accel_hooks");
  LooseCache cache;
  std::string reason;
  REQUIRE(cache.init(gm.wstring(), nullptr, &reason));
  t::bind(&cache, &next_create_a, &next_create_w, &next_attributes_a, &next_attributes_w);
  nl::fs_accel::set_enabled(true);
  const std::string base = narrow(gm.wstring());
  const std::string missing = base + "\\addons\\alpha\\materials\\models\\gone.vmt";
  const std::wstring missing_w(missing.begin(), missing.end());
  g_next_calls = 0;
  CHECK(t::create_a(missing.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr) == INVALID_HANDLE_VALUE);
  CHECK(GetLastError() == ERROR_FILE_NOT_FOUND);
  CHECK(t::create_w(missing_w.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr) == INVALID_HANDLE_VALUE);
  CHECK(GetLastError() == ERROR_FILE_NOT_FOUND);
  WIN32_FILE_ATTRIBUTE_DATA data{};
  CHECK(t::attributes_a(missing.c_str(), GetFileExInfoStandard, &data) == FALSE);
  CHECK(GetLastError() == ERROR_FILE_NOT_FOUND);
  CHECK(t::attributes_w(missing_w.c_str(), GetFileExInfoStandard, &data) == FALSE);
  CHECK(g_next_calls == 0);
  // An existing file, a directory open and a path outside the folders go on.
  const std::string present = base + "\\addons\\alpha\\materials\\models\\gun.vmt";
  t::create_a(present.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
  t::create_a(missing.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
  t::attributes_a((base + "\\materials\\x.vmt").c_str(), GetFileExInfoStandard, &data);
  CHECK(g_next_calls == 3);
  // A create in the folder drops it: the next miss there goes to Windows.
  t::create_a((base + "\\addons\\alpha\\new.txt").c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr);
  CHECK(g_next_calls == 4);
  t::create_a(missing.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
  CHECK(g_next_calls == 5);
  // Switched off: everything goes on.
  nl::fs_accel::set_enabled(false);
  t::attributes_a((base + "\\addons\\beta\\lua\\gone.lua").c_str(), GetFileExInfoStandard, &data);
  CHECK(g_next_calls == 6);
  nl::fs_accel::set_enabled(true);
  t::bind(nullptr, nullptr, nullptr, nullptr, nullptr);
}

TEST_CASE("fs_accel watcher: a change in a cached folder drops it") {
  const auto gm = make_tree("fs_accel_watcher");
  auto* cache = new LooseCache();  // the watcher thread keeps both for the process
  auto* watcher = new nl::fs_accel::Watcher();
  std::string reason;
  REQUIRE(watcher->arm(gm.wstring(), &reason));
  REQUIRE(cache->init(gm.wstring(), nullptr, &reason));
  REQUIRE(watcher->run(cache, &reason));
  const std::string base = narrow(gm.wstring());
  const std::string path = base + "\\addons\\beta\\lua\\beta\\new.lua";
  CHECK(verdict_of(*cache, path) == Verdict::MissingFile);
  touch(gm / "addons" / "beta" / "lua" / "beta" / "new.lua");
  // First the change is seen (a notification waits to be read, or beta is dropped already): nothing is answered.
  const std::string other = base + "\\addons\\alpha\\materials\\gone.vmt";
  bool seen = false;
  for (int i = 0; i < 300 && !seen; ++i) {
    seen = verdict_of(*cache, path) == Verdict::Pass;
    if (!seen) std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  CHECK(seen);
  // Then the watcher has read it and waits again: the other folder is answered again, beta is no longer cached.
  bool read = false;
  for (int i = 0; i < 300 && !read; ++i) {
    read = verdict_of(*cache, other) == Verdict::MissingFile;
    if (!read) std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  CHECK(read);
  CHECK(verdict_of(*cache, path) == Verdict::Pass);
  bool beta_cached = false;
  for (const auto& key : cache->keys()) beta_cached |= key == "addons\\beta";
  CHECK(!beta_cached);
}

TEST_CASE("fs_accel watcher: a change behind a link drops that link (ADR 0239)") {
  const LinkTree tree = make_link_tree("fs_accel_link_watcher");
  auto* cache = new LooseCache();  // the watcher thread keeps both for the process
  auto* watcher = new nl::fs_accel::Watcher();
  std::string reason;
  REQUIRE(watcher->arm(tree.gm.wstring(), &reason));
  REQUIRE(cache->init(tree.gm.wstring(), nullptr, &reason));
  REQUIRE(watcher->run(cache, &reason));
  const std::string base = narrow(tree.gm.wstring());
  const auto wait_for = [&](const std::string& path, Verdict wanted) {
    for (int i = 0; i < 300; ++i) {
      if (verdict_of(*cache, path) == wanted) return true;
      std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    return false;
  };
  const auto cached = [&](const char* key) {
    const auto keys = cache->keys();
    return std::find(keys.begin(), keys.end(), key) != keys.end();
  };
  const std::string through = base + "\\addons\\linked\\lua\\autorun\\new.lua";
  const std::string alpha = base + "\\addons\\alpha\\lua\\autorun\\gone.lua";
  CHECK(verdict_of(*cache, through) == Verdict::MissingFile);
  // A file written in the target (not through the link): the link's own watch sees it.
  touch(tree.targets / "real" / "lua" / "autorun" / "new.lua");
  CHECK(wait_for(through, Verdict::Pass));
  CHECK(wait_for(alpha, Verdict::MissingFile));  // read: the others are answered again
  bool dropped = false;
  for (int i = 0; i < 300 && !dropped; ++i) {
    dropped = !cached("addons\\linked");
    if (!dropped) std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  CHECK(dropped);
  CHECK(verdict_of(*cache, through) == Verdict::Pass);
  // A missing target appears: the watch on the folder it appears in drops that link.
  const std::string near_path = base + "\\addons\\broken_near\\lua\\x.lua";
  CHECK(verdict_of(*cache, near_path) == Verdict::MissingPath);
  touch(tree.targets / "gone" / "lua" / "x.lua");
  CHECK(wait_for(near_path, Verdict::Pass));
  bool near_dropped = false;
  for (int i = 0; i < 300 && !near_dropped; ++i) {
    near_dropped = !cached("addons\\broken_near");
    if (!near_dropped) std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  CHECK(near_dropped);
  // The far one's watch (on targets, its own entries) saw targets\gone appear too: it is dropped as well, safely.
  // A change elsewhere in targets' subtree is not its business once dropped; alpha is still answered.
  CHECK(wait_for(alpha, Verdict::MissingFile));
}

// The code validation of 2026-12-01 (A1): a link's target renamed away and replaced by another folder of its name sends
// nothing to the folder its watch holds open; nor does a junction pointed elsewhere in place. The watcher follows each
// link again every half second and drops one that leads to another folder.
TEST_CASE("fs_accel watcher: a link whose target is replaced under its name, or pointed elsewhere, is dropped (A1)") {
  const LinkTree tree = make_link_tree("fs_accel_link_moved");
  auto* cache = new LooseCache();  // the watcher thread keeps both for the process
  auto* watcher = new nl::fs_accel::Watcher();
  std::string reason;
  REQUIRE(watcher->arm(tree.gm.wstring(), &reason));
  REQUIRE(cache->init(tree.gm.wstring(), nullptr, &reason));
  REQUIRE(watcher->run(cache, &reason));
  const std::string base = narrow(tree.gm.wstring());
  const auto wait_for = [&](const std::string& path, Verdict wanted) {
    for (int i = 0; i < 300; ++i) {
      if (verdict_of(*cache, path) == wanted) return true;
      std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    return false;
  };
  const auto cached = [&](const char* key) {
    const auto keys = cache->keys();
    return std::find(keys.begin(), keys.end(), key) != keys.end();
  };
  const std::string fresh = base + "\\addons\\linked\\lua\\autorun\\fresh.lua";
  const std::string alpha = base + "\\addons\\alpha\\lua\\autorun\\gone.lua";
  CHECK(verdict_of(*cache, fresh) == Verdict::MissingFile);  // listed from targets\real
  // The target renamed away, a new folder made under its name with fresh.lua in it: the link leads there now.
  std::filesystem::rename(tree.targets / "real", tree.targets / "real_old");
  touch(tree.targets / "real" / "lua" / "autorun" / "fresh.lua");
  CHECK(wait_for(fresh, Verdict::Pass));
  bool dropped = false;
  for (int i = 0; i < 300 && !dropped; ++i) {
    dropped = !cached("addons\\linked");
    if (!dropped) std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  CHECK(dropped);
  CHECK(verdict_of(*cache, fresh) == Verdict::Pass);
  CHECK(wait_for(alpha, Verdict::MissingFile));  // the plain folders are still answered
}

TEST_CASE("fs_accel watcher: a junction pointed elsewhere in place is dropped (A1)") {
  const LinkTree tree = make_link_tree("fs_accel_link_repointed");
  auto* cache = new LooseCache();
  auto* watcher = new nl::fs_accel::Watcher();
  std::string reason;
  REQUIRE(watcher->arm(tree.gm.wstring(), &reason));
  REQUIRE(cache->init(tree.gm.wstring(), nullptr, &reason));
  REQUIRE(watcher->run(cache, &reason));
  const std::string base = narrow(tree.gm.wstring());
  const std::string other = base + "\\addons\\linked\\lua\\autorun\\other.lua";
  CHECK(verdict_of(*cache, other) == Verdict::MissingFile);
  touch(tree.targets / "other" / "lua" / "autorun" / "other.lua");
  // Rewrite the junction's target in place (FSCTL_SET_REPARSE_POINT on the existing link, as junction tools do).
  const std::wstring target = L"\\??\\" + (tree.targets / "other").wstring();
  const std::wstring print = (tree.targets / "other").wstring();
  std::vector<std::byte> buffer(sizeof(REPARSE_GUID_DATA_BUFFER) + 2 * (target.size() + print.size() + 2) * sizeof(wchar_t) + 64);
  struct MountPoint {
    DWORD tag;
    WORD length;
    WORD reserved;
    WORD substitute_offset;
    WORD substitute_length;
    WORD print_offset;
    WORD print_length;
  };
  auto* header = reinterpret_cast<MountPoint*>(buffer.data());
  auto* path = reinterpret_cast<wchar_t*>(buffer.data() + sizeof(MountPoint));
  std::memcpy(path, target.c_str(), (target.size() + 1) * sizeof(wchar_t));
  std::memcpy(path + target.size() + 1, print.c_str(), (print.size() + 1) * sizeof(wchar_t));
  header->tag = IO_REPARSE_TAG_MOUNT_POINT;
  header->substitute_offset = 0;
  header->substitute_length = static_cast<WORD>(target.size() * sizeof(wchar_t));
  header->print_offset = static_cast<WORD>((target.size() + 1) * sizeof(wchar_t));
  header->print_length = static_cast<WORD>(print.size() * sizeof(wchar_t));
  header->length = static_cast<WORD>(8 + (target.size() + print.size() + 2) * sizeof(wchar_t));
  const HANDLE link = CreateFileW((tree.gm / "addons" / "linked").c_str(), GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                                  nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  REQUIRE(link != INVALID_HANDLE_VALUE);
  DWORD returned = 0;
  const bool set = DeviceIoControl(link, FSCTL_SET_REPARSE_POINT, buffer.data(), 8 + header->length, nullptr, 0, &returned,
                                   nullptr) != FALSE;
  CloseHandle(link);
  REQUIRE(set);
  bool answered = false;
  for (int i = 0; i < 300 && !answered; ++i) {
    answered = verdict_of(*cache, other) == Verdict::Pass;
    if (!answered) std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  CHECK(answered);
  const auto keys = cache->keys();
  CHECK(std::find(keys.begin(), keys.end(), "addons\\linked") == keys.end());
}

TEST_CASE("fs_accel marker: a start that ended before its hooks settled leaves them out once") {
  using nl::fs_accel::MarkerCheck;
  using nl::fs_accel::ProcessStamp;
  const auto folder = nl::test::scratch_dir("fs_accel_marker");
  const std::wstring path = (folder / "data" / "nativeloader" / "load_accel_pending.txt").wstring();
  const ProcessStamp self = nl::fs_accel::current_stamp();
  CHECK(self.pid == GetCurrentProcessId());
  CHECK(self.created != 0);
  CHECK(nl::fs_accel::check_marker(path, self) == MarkerCheck::None);  // none yet
  REQUIRE(nl::fs_accel::write_marker(path, self));                     // its folders made
  CHECK(std::filesystem::exists(path));
  CHECK(nl::fs_accel::check_marker(path, self) == MarkerCheck::None);  // this process's own
  // Another process's marker: running, then gone.
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION child{};
  wchar_t command[] = L"cmd.exe /c exit 0";
  REQUIRE(CreateProcessW(nullptr, command, nullptr, nullptr, FALSE, CREATE_SUSPENDED | CREATE_NO_WINDOW, nullptr,
                         nullptr, &startup, &child));
  FILETIME created{}, exited{}, kernel{}, user{};
  REQUIRE(GetProcessTimes(child.hProcess, &created, &exited, &kernel, &user));
  const ProcessStamp other{child.dwProcessId,
                           (static_cast<unsigned long long>(created.dwHighDateTime) << 32) | created.dwLowDateTime};
  REQUIRE(nl::fs_accel::write_marker(path, other));
  CHECK(nl::fs_accel::check_marker(path, self) == MarkerCheck::Running);
  CHECK(!nl::fs_accel::clear_marker(path, self));  // not this process's: kept
  CHECK(std::filesystem::exists(path));
  TerminateProcess(child.hProcess, 0);
  WaitForSingleObject(child.hProcess, 5000);
  CHECK(nl::fs_accel::check_marker(path, self) == MarkerCheck::LeftOut);  // gone (its handle still open here)
  CloseHandle(child.hThread);
  CloseHandle(child.hProcess);
  // This process's id with another creation time: an earlier process that had the id.
  REQUIRE(nl::fs_accel::write_marker(path, ProcessStamp{self.pid, self.created - 1}));
  CHECK(nl::fs_accel::check_marker(path, self) == MarkerCheck::LeftOut);
  // This process's own comes off.
  REQUIRE(nl::fs_accel::write_marker(path, self));
  CHECK(nl::fs_accel::clear_marker(path, self));
  CHECK(!std::filesystem::exists(path));
  // Text that is no marker counts as none.
  std::ofstream(path) << "not a marker";
  CHECK(nl::fs_accel::check_marker(path, self) == MarkerCheck::None);
}

namespace {
// A FILETIME as the loader writes `time_utc` ("2026-12-03T12:05:30.311Z").
std::string utc_text(unsigned long long filetime) {
  FILETIME file{static_cast<DWORD>(filetime & 0xffffffffu), static_cast<DWORD>(filetime >> 32)};
  SYSTEMTIME time{};
  FileTimeToSystemTime(&file, &time);
  char text[40]{};
  std::snprintf(text, sizeof(text), "%04u-%02u-%02uT%02u:%02u:%02u.%03uZ", time.wYear, time.wMonth, time.wDay, time.wHour,
                time.wMinute, time.wSecond, time.wMilliseconds);
  return text;
}
}  // namespace

TEST_CASE("fs_accel marker: a start the loader saw quit cleanly does not leave the hooks out (ADR 0327)") {
  using nl::fs_accel::MarkerCheck;
  using nl::fs_accel::PreviousStart;
  using nl::fs_accel::ProcessStamp;
  constexpr unsigned long long kSecond = 10000000ull;
  const auto folder = nl::test::scratch_dir("fs_accel_marker_clean");
  const std::wstring path = (folder / "data" / "nativeloader" / "load_accel_pending.txt").wstring();
  const auto status_path = folder / "data" / "native-loader" / "status.json";
  std::filesystem::create_directories(status_path.parent_path());
  const ProcessStamp self = nl::fs_accel::current_stamp();
  // A start that is gone: its marker stayed (it ended before a map had loaded with the hooks).
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION child{};
  wchar_t command[] = L"cmd.exe /c exit 0";
  REQUIRE(CreateProcessW(nullptr, command, nullptr, nullptr, FALSE, CREATE_SUSPENDED | CREATE_NO_WINDOW, nullptr, nullptr,
                         &startup, &child));
  FILETIME created{}, exited{}, kernel{}, user{};
  REQUIRE(GetProcessTimes(child.hProcess, &created, &exited, &kernel, &user));
  const ProcessStamp gone{child.dwProcessId,
                          (static_cast<unsigned long long>(created.dwHighDateTime) << 32) | created.dwLowDateTime};
  TerminateProcess(child.hProcess, 0);
  WaitForSingleObject(child.hProcess, 5000);
  CloseHandle(child.hThread);
  CloseHandle(child.hProcess);
  REQUIRE(nl::fs_accel::write_marker(path, gone));
  const auto status = [&](unsigned long long pid, const std::string& reason, unsigned long long began) {
    std::ofstream(status_path, std::ios::binary)
        << "{\"schema\":1,\"process_id\":" << pid << ",\"previous_session\":{\"reason\":\"" << reason
        << "\",\"time_utc\":\"" << utc_text(began) << "\",\"folder\":\"\"},\"utc\":\"x\"}\n";
    return nl::fs_accel::previous_start(status_path.wstring(), self.pid);
  };
  // The loader saw it quit cleanly, its record beginning a second after the process: the hooks stay in.
  PreviousStart previous = status(self.pid, "clean", gone.created + kSecond);
  CHECK(previous.known);
  CHECK(previous.clean);
  CHECK(previous.began / 10000 == (gone.created + kSecond) / 10000);  // milliseconds kept
  CHECK(nl::fs_accel::check_marker(path, self, previous) == MarkerCheck::Clean);
  CHECK(nl::fs_accel::check_marker(path, self) == MarkerCheck::LeftOut);  // without the loader's record, as before
  // A crash, a hang ended by force: left out once, as before.
  CHECK(nl::fs_accel::check_marker(path, self, status(self.pid, "crash", gone.created + kSecond)) == MarkerCheck::LeftOut);
  CHECK(nl::fs_accel::check_marker(path, self, status(self.pid, "unknown", gone.created)) == MarkerCheck::LeftOut);
  // A clean start that is not the marker's (a later one, the marker older): left out.
  CHECK(nl::fs_accel::check_marker(path, self, status(self.pid, "clean", gone.created + 600 * kSecond)) ==
        MarkerCheck::LeftOut);
  CHECK(nl::fs_accel::check_marker(path, self, status(self.pid, "clean", gone.created - 60 * kSecond)) ==
        MarkerCheck::LeftOut);
  // Another start's status file says nothing about this one.
  previous = status(self.pid + 1, "clean", gone.created + kSecond);
  CHECK(!previous.known);
  CHECK(nl::fs_accel::check_marker(path, self, previous) == MarkerCheck::LeftOut);
  // No file, or text that is no status: unknown.
  std::filesystem::remove(status_path);
  CHECK(!nl::fs_accel::previous_start(status_path.wstring(), self.pid).known);
  std::ofstream(status_path, std::ios::binary) << "{\"process_id\":" << self.pid << ",\"previous_session\":null}";
  CHECK(!nl::fs_accel::previous_start(status_path.wstring(), self.pid).known);
  // A still-running process's marker stays Running whatever the loader recorded.
  REQUIRE(nl::fs_accel::write_marker(path, self));
  CHECK(nl::fs_accel::check_marker(path, self, PreviousStart{true, true, self.created}) == MarkerCheck::None);
}
