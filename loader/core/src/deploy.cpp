#include "nl/deploy.h"

#include "nl/core.h"
#include "nl/game_claim.h"
#include "nl/discovery.h"
#include "nl/enhancements.h"
#include "nl/gma.h"
#include "nl/legacy_migrate.h"
#include "nl/package.h"
#include "nl/paths.h"
#include "nl/sha256.h"
#include "nl/startup.h"
#include "nl/status.h"

#include <windows.h>

#include <algorithm>
#include <array>
#include <fstream>
#include <limits>
#include <map>
#include <memory>
#include <optional>
#include <set>
#include <stdexcept>
#include <utility>

namespace nl::deploy {

namespace {

using Path = std::filesystem::path;
using journal::File;
using journal::Generation;
using journal::Journal;
using journal::Step;

constexpr std::string_view kLoaderDir = "native-loader";
constexpr std::string_view kStaging = "native-loader/staging";
constexpr std::string_view kBackup = "native-loader/backup";
constexpr std::string_view kPackages = "native-loader/packages";
constexpr std::string_view kLock = "native-loader/lock";
constexpr std::string_view kPayloadPrefix = "native/payload/";
constexpr std::string_view kRootPrefix = "native/root/";
constexpr std::uint64_t kSpareBytes = std::uint64_t{64} << 20;  // left free after staging
constexpr std::size_t kMaxVersionInFolderName = 64;
constexpr std::size_t kNoPackage = static_cast<std::size_t>(-1);

// A package that cannot be deployed: its files fail their checks, or a target is taken. The run
// goes on without it.
class PackageProblem : public std::runtime_error {
 public:
  using std::runtime_error::runtime_error;
};

// Ends a planning pass: the package of decision `index` is re-planned as broken.
struct Broken {
  std::size_t index;
  std::string reason;
};

std::string fold(std::string_view path) {
  return paths::fold(path);
}

// Every folder above a relative path: "a/b/c" gives "a" and "a/b".
std::vector<std::string> ancestors(std::string_view path) {
  std::vector<std::string> out;
  for (std::size_t at = path.find('/'); at != std::string_view::npos; at = path.find('/', at + 1)) {
    out.emplace_back(path.substr(0, at));
  }
  return out;
}

// paths::within(path, kPackages), without its folded copies: it is asked about every file of a run.
bool is_payload(std::string_view path) {
  if (path.size() < kPackages.size() || (path.size() > kPackages.size() && path[kPackages.size()] != '/')) return false;
  for (std::size_t i = 0; i < kPackages.size(); ++i) {
    char c = path[i];
    if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
    if (c != kPackages[i]) return false;
  }
  return true;
}

// A generation's packages as a comparable set.
std::vector<std::string> package_set(const std::vector<journal::Package>& packages) {
  std::vector<std::string> out;
  for (const journal::Package& p : packages) out.push_back(p.id + "@" + p.manifest_sha256);
  std::sort(out.begin(), out.end());
  return out;
}

template <class T>
void append(std::vector<T>& to, const std::vector<T>& from) {
  to.insert(to.end(), from.begin(), from.end());
}

void add_dir(std::vector<std::string>& dirs, const std::string& dir) {
  const std::string key = fold(dir);
  if (std::none_of(dirs.begin(), dirs.end(), [&](const std::string& d) { return fold(d) == key; })) dirs.push_back(dir);
}

void sort_dirs(std::vector<std::string>& dirs) {
  std::sort(dirs.begin(), dirs.end(), [](const std::string& a, const std::string& b) { return fold(a) < fold(b); });
}

// The deployer's handle on native-loader\lock: one deployer per game folder at a time. Each asks to write and shares
// reading only, so two refuse each other whichever comes first, a loader up to 1.1.0 included, which shares nothing; a
// program that only reads the file (a virus scanner, in the moment after the last deployment closed it) is none.
// Windows closes the handle when the process ends, however it ends.
class Lock {
 public:
  Lock() = default;
  ~Lock() { release(); }
  Lock(const Lock&) = delete;
  Lock& operator=(const Lock&) = delete;

  bool acquire(const Path& file) {
    handle_ = CreateFileW(fs::long_path(file).c_str(), GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ, nullptr, OPEN_ALWAYS,
                          FILE_ATTRIBUTE_NORMAL, nullptr);
    if (handle_ != INVALID_HANDLE_VALUE) return true;
    error_ = GetLastError();
    return false;
  }

  void release() {
    if (handle_ != INVALID_HANDLE_VALUE) CloseHandle(handle_);
    handle_ = INVALID_HANDLE_VALUE;
  }

  unsigned long error() const { return error_; }

 private:
  HANDLE handle_ = INVALID_HANDLE_VALUE;
  unsigned long error_ = 0;
};

// Everything one command works with.
struct Run {
  Run(Path game_root, const Options& options, const char* action)
      : root(std::move(game_root)),
        listings(root),
        disk(options.filesystem ? *options.filesystem : fs::win32(), [this](std::uint64_t, std::string_view) { changed(); }),
        dry_run(options.dry_run),
        allow_running_game(options.allow_running_game),
        exclude_process_id(options.exclude_process_id),
        legacy_source(options.legacy_source),
        legacy_catalog(options.legacy_catalog ? options.legacy_catalog : &legacy::builtin_catalog()),
        progress(options.progress) {
    report.action = action;
  }

  Path at(std::string_view relative) const { return fs::join(root, relative); }
  void note(std::string text) { report.notes.push_back(std::move(text)); }
  void phase(Progress::Phase value) const {
    if (progress) progress->phase.store(value, std::memory_order_relaxed);
  }

  // The checks of a start read one listing per folder instead of asking Windows about every path
  // (ADR 0312). A change to the disk makes the listings out of date: they are dropped, and paths are
  // asked of Windows again until the next stretch of work that only reads (planning, a rollback's
  // checks) takes them up again with use_listings(). Payload files are always asked of Windows: they
  // may have other names (hard links between payload folders), whose changes a listing can miss.
  void changed() noexcept {
    listings.forget();
    listed = false;
  }
  void use_listings() noexcept { listed = true; }
  fs::Stat stat(std::string_view relative) {
    return listed && !is_payload(relative) ? listings.stat(relative) : fs::stat(at(relative));
  }
  void refuse_links(std::string_view relative) {
    if (listed && !is_payload(relative)) {
      listings.refuse_links(relative);
    } else {
      fs::refuse_links(root, relative);
    }
  }
  bool empty_directory(std::string_view relative) {
    return listed ? listings.empty_directory(relative) : fs::empty_directory(at(relative));
  }

  Path root;
  fs::Listings listings;
  bool listed = true;  // the listings may answer: nothing has changed since they were taken
  fs::Counting disk;   // every change goes through it, so the report can count them
  // Sources verified for a new generation or rollback stay closed to writers through the commit.
  std::vector<std::unique_ptr<fs::StableFile>> payload_handles;
  std::map<std::string, std::unique_ptr<fs::StableFile>> fresh_files, staged_links;
  // The loader's own files checked by size and time while held closed to writers (ADR 0392): a
  // removal, a replacement or a file taken back from the rollback copy moves this very file without
  // reading it again. Kept by the move's source until it moves, then by its target until the commit,
  // so that an undo in this run moves the same file back.
  std::map<std::string, std::unique_ptr<fs::StableFile>> held_moves, moved_held;
  // Only files hashed under a held handle for this conversion. Never persisted or
  // inferred from size and time. Recovery always rehashes an outstanding retirement.
  std::map<std::string, std::string> verified_retirements;
  std::uint64_t taken_back_files = 0, taken_back_bytes = 0;  // moved back from the rollback copy (ADR 0392)
  using PackageHash = std::pair<std::string, std::string>;
  std::map<PackageHash, std::set<std::string>> private_names;
  std::set<PackageHash> damaged;
  std::set<std::string> unsafe_folders;
  std::set<unsigned long> sharing_errors;
  std::map<std::string, std::string> shared_targets;
  bool try_links = true;
  bool staging_blocked = false;
  bool dry_run;
  bool allow_running_game;
  std::uint32_t exclude_process_id;
  std::optional<Path> legacy_source;
  const legacy::Catalog* legacy_catalog;
  Progress* progress;  // may be null
  Report report;
  SpaceFailure staging_space;
  std::set<std::string> carried;  // packages this run carries forward unchanged (ADR 0313)
  Journal journal;
};

void record_space_error(Run& run, DWORD code) noexcept;
void record_space_error(Run& run, const std::exception& error) noexcept {
  if (const auto* failure = dynamic_cast<const fs::Error*>(&error)) record_space_error(run, failure->code());
}

// The file, described by `s`, is as the loader recorded it: the same size and either the same time
// or, failing that (or always, with `hash`), the same SHA-256.
bool unchanged(const Path& file, const fs::Stat& s, const File& record, bool hash) {
  if (!s.exists || s.directory || s.link || s.size != record.size) return false;
  if (!hash && s.mtime == record.mtime) return true;
  return fs::hash_file(file).sha256 == record.sha256;
}

bool unchanged(const Path& file, const File& record, bool hash) {
  return unchanged(file, fs::stat(file), record, hash);
}

// The same for a path below the root, described by the run (its folder's listing, ADR 0312).
bool unchanged(Run& run, std::string_view relative, const File& record, bool hash) {
  if (hash) {
    fs::refuse_links(run.root, relative);
    return unchanged(run.at(relative), record, true);
  }
  return unchanged(run.at(relative), run.stat(relative), record, hash);
}

bool refuse(Run& run, std::string why) {
  run.report.outcome = "refused";
  run.report.error = std::move(why);
  return false;
}

void list_packages(Report& report, const std::vector<journal::Package>& packages) {
  report.packages.clear();
  for (const journal::Package& p : packages) report.packages.push_back(p.id + " " + p.version + (p.remix ? " (runtime)" : ""));
}

using DirClaims = std::map<std::size_t, std::string>;
constexpr std::size_t kIdentityChars = 48;
std::string claims_base(std::uint64_t tx) { return std::string(kStaging) + "/" + std::to_string(tx) + "/dir-claims"; }

// The intent stays schema 1. For new intents a private, flushed receipt identifies the exact
// empty directories reserved before intent. A released make_dir without proof is ambiguous.
DirClaims read_claims(Run& run, const journal::Pending& pending) {
  DirClaims claims;
  const auto receipt = claims_base(pending.transaction) + "/ids";
  try {
    fs::refuse_links(run.root, receipt);
    if (!fs::stat(run.at(receipt)).exists) return {};
    const auto bytes = fs::read_file(run.at(receipt), pending.steps.size() * kIdentityChars);
    std::size_t pos = 0;
    for (std::size_t i = 0; i < pending.steps.size(); ++i) {
      if (pending.steps[i].op != Step::Op::make_dir) continue;
      if (bytes.size() - pos < kIdentityChars) return {};
      claims.emplace(i, bytes.substr(pos, kIdentityChars));
      pos += kIdentityChars;
    }
    if (pos != bytes.size()) return {};
  } catch (const fs::Error& e) {
    run.note("Cannot identify the interrupted directory claims: " + std::string(e.what()));
    return {};
  }
  return claims;
}

void undo(Run& run, const Step& step, std::size_t i, const DirClaims& claims, bool completed) {
  const auto to = run.at(step.to);
  fs::Parents parents(run.root);
  try {
    fs::refuse_links(run.root, step.to);
    if (!fs::stat(to).exists) return;
    parents.pin(to);
    if (step.op == Step::Op::move) fs::refuse_links(run.root, step.from);
  } catch (const fs::Error& e) {
    if (e.code()) throw;
    run.note("Cannot undo an interrupted change: " + std::string(e.what()));
    return;
  }
  if (step.op == Step::Op::make_dir) {
    if (!fs::stat(to).directory) return;
    fs::StableFile dir(to, fs::StableFile::Access::directory);
    const auto claim = claims.find(i);
    if (claim == claims.end() || (!completed && fs::stat(run.at(claims_base(run.journal.pending->transaction) +
        "/" + std::to_string(i))).exists) || (!completed && claim->second.empty()) ||
        (!claim->second.empty() && run.disk.identity(dir) != claim->second)) {
      run.note("Uncertain ownership after interruption. Leaving directory " + step.to);
      return;
    }
    if (fs::empty_directory(to)) run.disk.erase(dir, parents);
    else {
      add_dir(run.journal.dirs, step.to);
      sort_dirs(run.journal.dirs);
    }
    return;
  }
  const auto from = run.at(step.from);
  if (fs::stat(from).exists) {
    run.note("Both names exist during recovery. Leaving " + step.from + " and " + step.to + " in place.");
    return;
  }
  parents.pin(from);
  // A file this run moved through a held handle goes back through it: the same file (ADR 0392).
  if (const auto held = run.moved_held.find(step.to); completed && held != run.moved_held.end()) {
    run.disk.rename(*held->second, from, parents);
    run.moved_held.erase(held);
    return;
  }
  const bool directory = step.sha256.empty();
  if (directory != fs::stat(to).directory || (directory && !fs::empty_directory(to))) return;
  fs::StableFile source(to, directory ? fs::StableFile::Access::directory : fs::StableFile::Access::mutate);
  if (!directory && source.hash().sha256 != step.sha256) {
    run.note("Changed file left in place during recovery: " + step.to);
    return;
  }
  run.disk.rename(source, from, parents);
}

// Undoes the transaction an earlier run did not commit.
void recover_pending(Run& run) {
  if (!run.journal.pending) return;
  const std::vector<Step> steps = run.journal.pending->steps;
  const auto claims = read_claims(run, *run.journal.pending);
  for (auto i = steps.size(); i > 0; --i) undo(run, steps[i-1], i-1, claims, false);
  run.journal.pending.reset();
  journal::save(run.disk, run.root, run.journal);
  run.report.recovered = true;
}

bool through_link(Run& run, std::string_view relative) {
  try {
    run.refuse_links(relative);
    return false;
  } catch (const fs::Error& e) {
    if (e.code()) throw;
    return true;
  }
}

// True if nothing can be moved to `relative`, a place in the loader's own folders: something is there
// already, a folder above it is a file, or the path passes through a link. Moves never replace
// (fs.cpp), so a move there would fail; at a place without a transaction number, every later run too.
bool occupied(Run& run, std::string_view relative) {
  if (through_link(run, relative)) return true;
  for (const std::string& dir : ancestors(relative)) {
    const fs::Stat s = run.stat(dir);
    if (s.exists && !s.directory) return true;
  }
  return run.stat(relative).exists;
}

// Where a file the loader displaces is kept as a changed copy (ADR 0035): backup/edits/<tx>/<path>,
// or, if that place is taken (copies kept before an uninstall reset the journal's numbering), the
// first free backup/edits/<tx>-<n>/<path>. The loader never deletes these copies.
std::string free_edits_path(Run& run, std::uint64_t tx, std::string_view path) {
  const std::string base = std::string(journal::kEdits) + "/" + std::to_string(tx);
  std::string kept = base + "/" + std::string(path);
  for (unsigned n = 2; n < 1000 && occupied(run, kept); ++n) kept = base + "-" + std::to_string(n) + "/" + std::string(path);
  return kept;
}

void make_parents(Run& run, std::string_view file, fs::Parents& pins);
void make_parents(Run& run, std::string_view file) {
  fs::Parents pins(run.root);
  make_parents(run, file, pins);
}

// Puts back the originals (ADR 0035) whose path no generation refers to any more: a package
// stopped placing the file, or everything was uninstalled. One whose path is taken again, or whose
// kept copy changed, stays where it is. Returns false if one could not be moved yet.
bool restore_originals(Run& run, bool& changed) {
  if (run.journal.originals.empty()) return true;  // nothing kept: no need to index every path
  std::set<std::string> managed;
  for (const std::optional<Generation>* g : {&run.journal.current, &run.journal.previous}) {
    if (!*g) continue;
    for (const File& f : (*g)->files) managed.insert(fold(f.path));
  }
  bool complete = true;
  std::vector<File> originals;
  for (const File& o : run.journal.originals) {
    const std::string kept = std::string(journal::kOriginals) + "/" + o.path;
    if (managed.count(fold(o.path))) {
      originals.push_back(o);
      continue;
    }
    if (through_link(run, kept) || through_link(run, o.path)) {
      run.note(o.path + ": its original stays at " + kept + ", because one of the two paths now passes through a link");
      originals.push_back(o);
      continue;
    }
    try {
      fs::refuse_links(run.root, kept);
      if (!unchanged(run.at(kept), o, true)) {
        run.note(o.path + ": its original at " + kept + " is gone or changed, so the loader no longer puts it back");
        changed = true;
        continue;
      }
      if (run.stat(o.path).exists) {
        run.note(o.path + ": its original stays at " + kept + ", because another file is there now");
        originals.push_back(o);
        continue;
      }
      make_parents(run, o.path);
      fs::refuse_links(run.root, kept);
      fs::refuse_links(run.root, o.path);
      fs::Parents parents(run.root);
      parents.pin(run.at(kept));
      parents.pin(run.at(o.path));
      fs::StableFile original(run.at(kept), fs::StableFile::Access::mutate);
      if (original.hash().sha256 != o.sha256) throw fs::Error("the kept original changed before restoration", 0);
      run.disk.rename(original, run.at(o.path), parents);
      run.report.changes.push_back({"restore-original", o.path});
      changed = true;
    } catch (const fs::Error& e) {
      run.note(o.path + ": its original could not be put back yet (" + e.what() + "); the next run tries again");
      originals.push_back(o);
      complete = false;
    }
  }
  run.journal.originals = std::move(originals);
  return complete;
}

// Clean-up: the staging folder, retired files that are still unchanged, originals to put back, and
// the empty folders the loader made. Each part can be interrupted and redone. Something that cannot
// be removed now (open in another program, read-only) stays listed and is tried again by the next
// run, so clean-up never stops a command; only a journal that cannot be written does. Returns false
// if something stayed.
bool collect(Run& run) {
  bool complete = true;
  if (fs::stat(run.at(kStaging)).exists) {
    try {
      fs::refuse_links(run.root, kStaging);
      fs::discard_staging(run.disk, run.root, run.at(kStaging));
    } catch (const fs::Error& e) {
      run.staging_blocked = true;
      run.note(std::string("the staging folder could not be removed yet (") + e.what() + "); the next run tries again");
      complete = false;
    }
  }
  std::vector<File> retired;  // what stays to be deleted
  for (const File& f : run.journal.retired) {
    const Path file = run.at(f.path);
    try {
      try {
        fs::refuse_links(run.root, f.path);
      } catch (const fs::Error& e) {
        if (e.code()) throw;
        run.note(f.path + ": not deleted, because its path now passes through a link");
        continue;
      }
      const fs::Stat s = fs::stat(file);
      if (!s.exists) continue;
      if (s.directory || s.size != f.size) {
        run.note(f.path + ": not deleted, because it changed after the loader placed it");
        continue;
      }
      fs::Parents parents(run.root);
      parents.pin(file);
      fs::StableFile held(file, fs::StableFile::Access::mutate);
      // The same verified file can still be held closed to writers from before
      // the rename. Match the freshly opened name by volume and full file ID
      // before reusing that hash. A replacement or an unavailable ID needs a read.
      bool verified = false;
      if (auto moved = run.moved_held.extract(f.path); !moved.empty()) {
        const auto hash = run.verified_retirements.find(f.path);
        const auto id = held.identity();
        verified = hash != run.verified_retirements.end() && hash->second == f.sha256 &&
                   !id.empty() && id == moved.mapped()->identity();
      }
      if (!verified && held.hash().sha256 != f.sha256) {
        run.note(f.path + ": not deleted, because it changed after the loader placed it");
      } else if (held.info().readonly) {
        run.note(f.path + ": not deleted, because it is read-only; clear the flag and the next run deletes it");
        retired.push_back(f);
        complete = false;
      } else {
        run.disk.erase(held, parents);
        run.report.changes.push_back({"delete", f.path});
      }
    } catch (const fs::Error& e) {
      run.note(f.path + ": could not be deleted yet (" + e.what() + "); the next run tries again");
      retired.push_back(f);
      complete = false;
    }
  }
  bool changed = retired.size() != run.journal.retired.size();
  run.journal.retired = std::move(retired);
  // Before the folders: an original's folder may be one the loader made, which it then keeps.
  if (!restore_originals(run, changed)) complete = false;
  std::vector<std::string> dirs = run.journal.dirs;
  std::sort(dirs.begin(), dirs.end(), [](const std::string& a, const std::string& b) { return fold(a) > fold(b); });  // children first
  std::vector<std::string> kept;
  for (const std::string& dir : dirs) {
    const Path path = run.at(dir);
    if (through_link(run, dir)) {
      changed = true;  // a link now: no longer the loader's folder
      continue;
    }
    try {
      const fs::Stat s = run.stat(dir);
      if (!s.exists || !s.directory) {
        changed = true;  // gone, or replaced by a file
      } else if (run.empty_directory(dir)) {
        fs::Parents parents(run.root);
        parents.pin(path);
        fs::StableFile empty(path, fs::StableFile::Access::directory);
        run.disk.erase(empty, parents);  // NTFS checks that this very directory is still empty
        changed = true;
      } else {
        kept.push_back(dir);
      }
    } catch (const fs::Error& e) {
      run.note(dir + ": folder could not be removed yet (" + e.what() + "); the next run tries again");
      kept.push_back(dir);
      complete = false;
    }
  }
  if (changed) {
    sort_dirs(kept);
    run.journal.dirs = std::move(kept);
    journal::save(run.disk, run.root, run.journal);
  }
  return complete;
}

// Clean-up after a commit: a failure there does not undo the deployment, the next run finishes it.
void finish(Run& run) {
  run.fresh_files.clear();
  run.staged_links.clear();
  run.payload_handles.clear();
  run.held_moves.clear();
  try {
    collect(run);
  } catch (const std::exception& e) {
    run.note(std::string("clean-up stopped (") + e.what() + "); the next run finishes it");
  }
  run.moved_held.clear();
  run.verified_retirements.clear();
}

// The start of every command: game check, lock, journal, recovery, clean-up. False when there is
// nothing to work on (outcome "unchanged") or the command is refused.
bool begin(Run& run, Lock& lock) {
  const fs::Stat dir = fs::stat(run.at(kLoaderDir));
  if (!dir.exists) {
    run.report.outcome = "unchanged";  // no native-loader folder: no config.json, nothing deployed
    return false;
  }
  if (!dir.directory || dir.link) {
    return refuse(run, "native-loader is not an ordinary folder (a file, junction or link); the loader only works in a real folder");
  }
  // Its own folders must not lead elsewhere either: moves between them must stay on this volume.
  for (const std::string_view own : {kStaging, kPackages, kBackup}) {
    try {
      fs::refuse_links(run.root, own);
    } catch (const fs::Error& e) {
      return refuse(run, e.what());
    }
  }
  if (!run.dry_run) {
    if (const auto reason = run.allow_running_game ? std::string{} : game_claim::blocker(run.root, run.exclude_process_id); !reason.empty()) {
      run.report.blocked_by = Report::BlockedBy::running_game;
      return refuse(run, reason);
    }
    if (!lock.acquire(run.at(kLock))) {
      record_space_error(run, lock.error());
      if (lock.error() == ERROR_SHARING_VIOLATION) run.report.blocked_by = Report::BlockedBy::deployer_lock;
      return refuse(run, lock.error() == ERROR_SHARING_VIOLATION
                             ? std::string("another deployment is running in this folder")
                             : "cannot open native-loader/lock (Windows error " + std::to_string(lock.error()) + ")");
    }
  }
  if (auto loaded = journal::load(run.root)) run.journal = std::move(*loaded);
  if (run.dry_run) {
    if (run.journal.pending) run.note("an interrupted deployment will be undone first when this runs for real");
    return true;
  }
  // A journal write that was cut off before its rename leaves only this temporary file.
  const Path stale = run.at(std::string(journal::kPath) + ".tmp");
  if (fs::stat(stale).exists) run.disk.remove_file(stale);
  recover_pending(run);
  collect(run);
  return true;
}

void check_before_commit(Run& run, const Generation& next);

DirClaims reserve_dirs(Run& run, const std::vector<Step>& steps, std::uint64_t tx) {
  DirClaims claims;
  std::string receipt;
  const auto base = claims_base(tx);
  for (std::size_t i = 0; i < steps.size(); ++i) {
    if (steps[i].op != Step::Op::make_dir) continue;
    if (claims.empty()) make_parents(run, base + "/ids");
    const auto slot = run.at(base + "/" + std::to_string(i));
    run.disk.create_directory(slot);
    fs::StableFile dir(slot, fs::StableFile::Access::directory);
    auto id = run.disk.identity(dir);
    receipt += id.empty() ? std::string(kIdentityChars, '-') : id;
    claims.emplace(i, std::move(id));
  }
  if (!claims.empty()) fs::write_atomic(run.disk, run.at(base + "/ids"), receipt);
  return claims;
}

void place_step(Run& run, const Step& step, std::size_t i, std::uint64_t tx, const DirClaims& claims, fs::Parents& parents) {
  const auto target = run.at(step.to);
  parents.pin(target);
  if (step.op == Step::Op::make_dir) {
    const auto slot = run.at(claims_base(tx) + "/" + std::to_string(i));
    parents.pin(slot);
    fs::StableFile reserved(slot, fs::StableFile::Access::directory);
    const auto& id = claims.at(i);
    if ((!id.empty() && run.disk.identity(reserved) != id) || !fs::empty_directory(slot))
      throw fs::Error("reserved directory changed before placement: " + step.to, 0);
    run.disk.rename(reserved, target, parents);
    return;
  }
  const auto from = run.at(step.from);
  parents.pin(from);
  const auto held = run.held_moves.find(step.from);
  if (held != run.held_moves.end()) {
    // Checked by size and time and held closed to writers since (ADR 0392): this very file moves.
    run.disk.rename(*held->second, target, parents);
    run.moved_held[step.to] = std::move(held->second);
    run.held_moves.erase(held);
    return;
  }
  const auto fresh = run.fresh_files.find(step.from);
  if (fresh != run.fresh_files.end()) {
    // This is the same non-write-shared kernel file that received and flushed the hashed bytes.
    run.disk.rename(*fresh->second, target, parents);
    run.fresh_files.erase(fresh);
    return;
  }
  fs::StableFile source(from, step.sha256.empty() ? fs::StableFile::Access::directory : fs::StableFile::Access::mutate);
  if (!step.sha256.empty() && source.hash().sha256 != step.sha256)
    throw fs::Error("transaction source changed before its move: " + step.from, 0);
  const auto linked = run.staged_links.find(step.from);
  if (linked != run.staged_links.end()) {
    const auto id = run.disk.identity(*linked->second);
    if (id.empty() || id != run.disk.identity(source)) throw fs::Error("staged link changed before placement: " + step.from, 0);
    run.shared_targets.emplace(step.to, id);
  }
  run.disk.rename(source, target, parents);
}

// Makes the steps, then commits `next`. Any failure before the commit undoes them, so the install
// is as it was; a crash instead leaves `pending` in the journal for the next run to undo.
bool transact(Run& run, Journal next, const std::vector<Step>& steps, std::uint64_t tx, const char* action) {
  Journal& j = run.journal;
  const auto claims = reserve_dirs(run, steps, tx);
  std::size_t completed = 0;
  j.pending = journal::Pending{tx, action, steps};
  j.next = tx + 1;  // a number is never reused, even if this transaction is undone
  journal::save(run.disk, run.root, j);
  try {
    // The renames are deferred: each barrier makes every rename since the one before durable
    // (fs::Parents). A step waits for a barrier only when an earlier step since the last one
    // changed its source, its target or a folder above or below either; the last barrier comes
    // before the commit record. So at any power cut the renames since the last barrier are
    // independent of each other, and recovery can undo or keep each on its own (ADR 0312).
    fs::Parents parents(run.root, true);
    std::set<std::string> unflushed;  // folded paths changed since the last barrier
    const auto waits = [&](const std::string& path) {
      if (path.empty()) return false;
      const std::string key = fold(path);
      for (std::string up = key;;) {
        if (unflushed.count(up)) return true;
        const auto slash = up.rfind('/');
        if (slash == std::string::npos) break;
        up.resize(slash);
      }
      const auto below = unflushed.lower_bound(key + "/");
      return below != unflushed.end() && below->starts_with(key + "/");
    };
    for (; completed < steps.size(); ++completed) {
      const Step& step = steps[completed];
      if (waits(step.to) || waits(step.from)) {
        run.disk.flush(parents);
        unflushed.clear();
      }
      try {
        place_step(run, step, completed, tx, claims, parents);
      } catch (const fs::Changed&) {
        ++completed;  // the rename happened before its durability barrier failed
        throw;
      }
      unflushed.insert(fold(step.to));
      if (!step.from.empty()) unflushed.insert(fold(step.from));
    }
    run.disk.flush(parents);  // every placement and both of its folders precede the commit record
    if (parents.reopen_error()) run.note("The volume refused a write-through rename (Windows error " +
        std::to_string(parents.reopen_error()) + "); its folders were flushed after each rename instead.");
    if (next.current) check_before_commit(run, *next.current);
    journal::save(run.disk, run.root, next);
  } catch (const std::exception& e) {
    run.payload_handles.clear();
    run.staged_links.clear();
    run.fresh_files.clear();
    run.held_moves.clear();  // not moved yet; the moved ones stay held for the undo below
    run.report.outcome = "failed";
    run.report.error = e.what();
    record_space_error(run, e);
    try {
      while (completed) { --completed; undo(run, steps[completed], completed, claims, true); }
      run.moved_held.clear();
      j.pending.reset();
      journal::save(run.disk, run.root, j);
      run.report.error += "; the change was undone";
    } catch (const std::exception& again) {
      if (!run.report.space_failure) record_space_error(run, again);
      run.report.error += std::string("; undoing it failed too (") + again.what() + "), so the next run finishes undoing it";
    }
    run.moved_held.clear();
    return false;
  }
  run.payload_handles.clear();  // a retired generation may name a file we held via another link
  run.held_moves.clear();
  std::erase_if(run.moved_held, [&](const auto& entry) { return !run.verified_retirements.contains(entry.first); });
  enhancements::retire_metadata(run.root, run.journal, next);
  run.journal = std::move(next);
  return true;
}

// Every physical file a journal refers to (adopted ones excepted), by folded path. A previous-
// generation file is in place unless the current generation replaced or removed it, which moved it
// into previous_backup.
std::map<std::string, File> locations(const Journal& j) {
  std::map<std::string, File> out;
  std::set<std::string> in_place;
  if (j.current) {
    for (const File& f : j.current->files) {
      in_place.insert(fold(f.path) + "@" + f.sha256);
      if (!f.adopted) out.emplace(fold(f.path), f);
    }
  }
  if (j.previous) {
    for (const File& f : j.previous->files) {
      if (f.adopted) continue;
      File at = f;
      if (!is_payload(f.path) && !j.previous_backup.empty() && !in_place.count(fold(f.path) + "@" + f.sha256)) {
        at.path = j.previous_backup + "/" + f.path;
      }
      std::string key = fold(at.path);
      out.emplace(std::move(key), std::move(at));
    }
  }
  return out;
}

// Moves the entries the way `steps` move files and folders.
void follow_moves(std::map<std::string, File>& entries, const std::vector<Step>& steps) {
  for (const Step& step : steps) {
    if (step.op != Step::Op::move) continue;
    std::vector<File> moved;
    const std::string from = fold(step.from);
    const auto take = [&](auto it) {
      File f = std::move(it->second);
      f.path = step.to + f.path.substr(step.from.size());
      moved.push_back(std::move(f));
      return entries.erase(it);
    };
    if (auto it = entries.find(from); it != entries.end()) take(it);
    if (step.sha256.empty()) {  // a folder move also relocates its descendants
      const std::string prefix = from + "/";
      for (auto it = entries.lower_bound(prefix); it != entries.end() && it->first.starts_with(prefix);) it = take(it);
    }
    for (File& f : moved) {
      std::string key = fold(f.path);
      entries.emplace(std::move(key), std::move(f));
    }
  }
}

// Files `before` refers to that `after` no longer does once `steps` moved them: they are retired.
// `left` are current files the loader stops tracking and leaves in place.
// Drops packages `ids` from the previous generation (their package and file records). The files
// no generation refers to any more are then retired by retired_after, and the clean-up deletes only
// those that are still as recorded (ADR 0313).
void prune_previous(Journal& next, const std::set<std::string>& ids) {
  if (!next.previous || ids.empty()) return;
  std::erase_if(next.previous->files, [&](const File& f) { return ids.count(f.package) > 0; });
  std::erase_if(next.previous->packages, [&](const journal::Package& p) { return ids.count(p.id) > 0; });
  if (next.previous->packages.empty()) {
    next.previous.reset();  // nothing is left to roll back to
    next.previous_backup.clear();
  }
}

std::vector<File> retired_after(const Journal& before, const std::vector<Step>& steps, const Journal& after,
                                const std::set<std::string>& left) {
  std::map<std::string, File> old = locations(before);
  for (const std::string& key : left) old.erase(key);
  follow_moves(old, steps);
  const std::map<std::string, File> now = locations(after);
  std::vector<File> out;
  for (const auto& entry : old) {
    if (!now.count(entry.first)) out.push_back(entry.second);
  }
  return out;
}

// --- apply ---------------------------------------------------------------------------------------

struct Staged {
  std::string from;  // where it is in the staging folder, relative to the root
  std::string sha256;
  std::uint64_t size = 0;
  std::uint64_t mtime = 0;
};
using StagedFiles = std::map<std::string, Staged>;          // by folded package path
using StagedByPackage = std::map<std::size_t, StagedFiles>;  // by decision index

std::string staging_base(std::uint64_t tx, std::size_t index) {
  return std::string(kStaging) + "/" + std::to_string(tx) + "/" + std::to_string(index);
}

// Creates the missing folders above `file` (relative). Staging only, so no journal entry is needed.
void make_parents(Run& run, std::string_view file, fs::Parents& pins) {
  const auto target = run.at(file);
  try {
    pins.pin(target);
    return;
  } catch (const fs::Error& e) {
    if (e.code() != ERROR_PATH_NOT_FOUND && e.code() != ERROR_FILE_NOT_FOUND) throw;
  }
  for (const std::string& dir : ancestors(file)) {
    pins.pin(run.at(dir));
    const fs::Stat s = fs::stat(run.at(dir));
    if (!s.exists) {
      run.disk.create_directory(run.at(dir));
    } else if (!s.directory || s.link) {
      throw fs::Error(dir + " is not an ordinary folder", 0);
    }
  }
  pins.pin(target);
}

// Writes the files a package delivers into staging, checking each against its manifest entry.
class StagingSink final : public package::Sink {
 public:
  StagingSink(Run& run, const manifest::Manifest& manifest, const std::map<std::string, std::string>& targets, StagedFiles& out)
      : run_(&run), parents_(run.root), targets_(&targets), out_(&out) {
    for (const auto& file : manifest.files) infos_.emplace(fold(file.first), &file);
  }

  void begin(const package::Entry& entry) override {
    key_ = fold(entry.path);
    const auto info = infos_.find(key_);
    const auto target = targets_->find(key_);
    if (info == infos_.end() || target == targets_->end()) throw PackageProblem("it delivered an unexpected file " + entry.path);
    file_ = info->second;
    to_ = target->second;
    make_parents(*run_, to_, parents_);
    writer_ = run_->disk.create_staged_file(run_->at(to_));
    hasher_ = std::make_unique<sha256::Hasher>();
    written_ = 0;
  }

  void data(const unsigned char* bytes, std::size_t size) override {
    written_ += size;
    if (written_ > file_->second.size) throw PackageProblem(file_->first + " is larger than its manifest says");
    hasher_->update(bytes, size);
    writer_->write(bytes, size);
    if (run_->progress) run_->progress->done.fetch_add(size, std::memory_order_relaxed);
  }

  void end() override {
    if (written_ != file_->second.size) throw PackageProblem(file_->first + " is smaller than its manifest says");
    const std::string sha = hasher_->finish_hex();
    if (sha != file_->second.sha256) throw PackageProblem(file_->first + " does not match its SHA-256 in the manifest");
    auto proof = writer_->seal();
    writer_.reset();
    const auto time = proof ? proof->info().mtime : fs::stat(run_->at(to_)).mtime;
    if (proof) run_->fresh_files.emplace(to_, std::move(proof));
    (*out_)[key_] = {to_, sha, written_, time};
  }

 private:
  using ManifestFile = std::pair<std::string, manifest::FileInfo>;
  Run* run_;
  fs::Parents parents_;
  const std::map<std::string, std::string>* targets_;
  StagedFiles* out_;
  std::map<std::string, const ManifestFile*> infos_;
  const ManifestFile* file_ = nullptr;
  std::string key_;
  std::string to_;
  std::unique_ptr<fs::Writer> writer_;
  std::unique_ptr<sha256::Hasher> hasher_;
  std::uint64_t written_ = 0;
};

// An active package of the plan, worked out against the journal and the disk.
struct Planned {
  struct Root {
    std::string path;          // target relative to the root, as the manifest spells it
    std::string package_path;  // native/root/<path>
    manifest::FileInfo info;
    manifest::Policy policy = manifest::Policy::replace_owned;
  };
  std::size_t index = 0;  // decision (and candidate) index in the plan
  const package::Package* package = nullptr;
  journal::Package record;
  bool stage_payload = false;  // the payload goes into a new folder
  std::vector<File> payload;   // records of a reused payload folder
  std::vector<Root> roots;
};

const Generation* generation(const std::optional<Generation>& g) {
  return g ? &*g : nullptr;
}

// The files of a generation's payload folder `folder`.
std::vector<const File*> files_in(const Generation& gen, const std::string& folder) {
  std::vector<const File*> out;
  for (const File& f : gen.files) {
    if (f.path.size() > folder.size() && paths::within(f.path, folder)) out.push_back(&f);
  }
  return out;
}

// Only files of this package in one of its own version folders may be shared.
bool private_folder(const journal::Package& p) {
  const std::string owner = std::string(kPackages) + "/" + p.id + "/";
  return p.payload.starts_with(owner) && p.payload.size() > owner.size() &&
         p.payload.find('/', owner.size()) == std::string::npos;
}

bool placed(const fs::Stat& s, const File& f) {
  return s.exists && !s.directory && !s.link && s.size == f.size && s.mtime == f.mtime;
}

// The loader's own file at `relative`, held closed to writers, if its size and time are still the
// ones recorded (ADR 0392); null when they are not, when it is gone, or when another program has it
// open for writing. A null answer sends the caller back to reading the file's SHA-256.
std::unique_ptr<fs::StableFile> hold_unchanged(Run& run, std::string_view relative, const File& record) {
  try {
    fs::refuse_links(run.root, relative);
    auto held = std::make_unique<fs::StableFile>(run.at(relative), fs::StableFile::Access::mutate);
    if (!placed(held->info(), record)) return nullptr;
    return held;
  } catch (const fs::Error&) {
    return nullptr;
  }
}

// The time of a file that kept the size and SHA-256 recorded but not the time (ADR 0392): read under
// one handle closed to writers, so the time found goes with the bytes hashed. nullopt when the bytes
// changed; throws fs::Error when the file cannot be read that way.
std::optional<std::uint64_t> same_bytes_since(Run& run, std::string_view relative, const File& record) {
  fs::refuse_links(run.root, relative);
  fs::StableFile file(run.at(relative));
  const fs::Stat info = file.info();
  if (!info.exists || info.directory || info.link || info.size != record.size) return std::nullopt;
  if (file.hash().sha256 != record.sha256) return std::nullopt;
  return info.mtime;
}

// Keep only journal names inside the owning package's private version directories. A normalized
// name and file ID from each opened handle prevent two spellings of one name from counting twice.
void index_private_names(Run& run, const Generation& gen) {
  std::map<std::string, std::string> folders;
  for (const auto& p : gen.packages) if (private_folder(p)) folders.emplace(p.id, p.payload);
  for (const auto& f : gen.files) {
    if (!is_payload(f.path) || f.adopted) continue;
    const auto dir = folders.find(f.package);
    if (dir != folders.end() && f.path.size() > dir->second.size() && paths::within(f.path, dir->second))
      run.private_names[{f.package, f.sha256}].insert(f.path);
  }
}

bool known_names(Run& run, const File& f, const fs::StableFile& file) {
  const auto id = run.disk.identity(file);
  const auto count = file.links();
  if (id.empty() || !count) return false;
  if (count == 1) return true;
  const auto candidates = run.private_names.find({f.package, f.sha256});
  if (candidates == run.private_names.end() || count > candidates->second.size()) return false;
  std::set<std::wstring> names;
  for (const auto& path : candidates->second) {
    fs::refuse_links(run.root, path);
    if (!fs::stat(run.at(path)).exists) continue;
    fs::StableFile other(run.at(path));
    if (run.disk.identity(other) == id) {
      auto name = other.canonical_name();
      if (name.empty()) return false;
      names.insert(std::move(name));
    }
  }
  return names.size() == count && file.links() == count;
}

bool check_payload(Run& run, const File& f, bool verify, bool for_link = false) {
  fs::refuse_links(run.root, f.path);
  const Path path = run.at(f.path);
  if (!placed(fs::stat(path), f)) {
    run.damaged.insert({f.package, f.sha256});
    return false;
  }
  if (!verify) return true;
  auto handle = std::make_unique<fs::StableFile>(path, for_link);
  const auto info = handle->info();
  if (!placed(info, f) || handle->hash().sha256 != f.sha256) {
    run.damaged.insert({f.package, f.sha256});
    return false;
  }
  if (info.readonly && run.report.action == "apply") return false;
  if (!known_names(run, f, *handle)) {
    if (run.sharing_errors.insert(ERROR_INVALID_DATA).second)
      run.note("Cannot account for every private name of " + f.path + ". This file cannot be shared.");
    return false;
  }
  run.payload_handles.push_back(std::move(handle));
  return true;
}

// Enumerate only directories named by the records, checking each component before looking inside.
// A matching record count alone says nothing about extra DLLs beside the recorded ones.
struct FoldLess {
  bool operator()(const std::string& a, const std::string& b) const { return fold(a) < fold(b); }
};
using Inventory = std::map<std::string, fs::Listings::Children, FoldLess>;

bool expected_children(const journal::Package& p, const std::vector<const File*>& files, Inventory& dirs) {
  if (!private_folder(p) || files.empty()) return false;
  for (const File* f : files) {
    if (f->adopted || f->package != p.id || !f->path.starts_with(p.payload + "/")) return false;
    std::string dir = p.payload;
    for (std::size_t begin = dir.size() + 1;;) {
      const auto slash = f->path.find('/', begin);
      const auto name = f->path.substr(begin, slash - begin);
      const bool subdir = slash != std::string::npos;
      const auto [entry, added] = dirs[dir].emplace(fold(name), subdir);
      if (!added && (!subdir || !entry->second)) return false;
      if (!subdir) break;
      dir += "/" + name;
      begin = slash + 1;
    }
  }
  return true;
}

bool exact_folder(Run& run, const journal::Package& p, const std::vector<const File*>& files, fs::Listings& listings) {
  Inventory dirs;
  if (!expected_children(p, files, dirs)) return false;
  for (const auto& [dir, children] : dirs) {
    fs::refuse_links(run.root, dir);
    try {
      if (!listings.exactly(dir, children)) return false;
    } catch (const fs::Error& e) {
      throw fs::Error("Cannot verify private directory " + dir + " (Windows error " + std::to_string(e.code()) + ")", e.code());
    }
  }
  return true;
}

void sharing_unavailable(Run& run, const fs::Error& e, bool creating_link = false) {
  const bool volume = creating_link && (e.code() == ERROR_NOT_SUPPORTED || e.code() == ERROR_INVALID_FUNCTION);
  if (volume) run.try_links = false;
  if (run.sharing_errors.insert(e.code()).second)
    run.note("private payload sharing unavailable (" + std::string(e.what()) + "). Extracting " +
             (volume ? "remaining files on this volume." : "the affected file from the package."));
}

bool reuse_payload(Run& run, Planned& p, bool verify) {
  std::map<std::string, const manifest::FileInfo*> by_path;
  for (const auto& [path, info] : p.package->manifest.files) {
    if (paths::within(path, "native/payload")) by_path.emplace(path.substr(kPayloadPrefix.size()), &info);
  }
  std::set<std::string> tried;
  for (const Generation* gen : {generation(run.journal.current), generation(run.journal.previous)}) {
    if (!gen) continue;
    for (const journal::Package& kept : gen->packages) {
      if (kept.id != p.record.id || !private_folder(kept) || !tried.insert(kept.payload).second) continue;
      const auto held = files_in(*gen, kept.payload);
      if (held.size() != by_path.size()) continue;
      const bool same = std::all_of(held.begin(), held.end(), [&](const File* f) {
        const auto want = by_path.find(f->path.substr(kept.payload.size() + 1));
        return want != by_path.end() && want->second->size == f->size && want->second->sha256 == f->sha256;
      });
      if (!same) continue;
      const auto before = run.payload_handles.size();
      try {
        const bool exact = exact_folder(run, kept, held, run.listings);
        if (!exact) run.unsafe_folders.insert(kept.payload);
        if (exact && std::all_of(held.begin(), held.end(), [&](const File* f) { return check_payload(run, *f, verify); })) {
          p.record.payload = kept.payload;
          p.payload.clear();
          for (std::size_t n = 0; n < held.size(); ++n) {
            p.payload.push_back(*held[n]);
            if (verify) run.shared_targets[held[n]->path] = run.disk.identity(*run.payload_handles[before + n]);
          }
          return true;
        }
      } catch (const fs::Error& e) {
        sharing_unavailable(run, e);
      }
      run.payload_handles.resize(before);
    }
  }
  return false;
}

void check_before_commit(Run& run, const Generation& next) {
  // Recheck activation's own view after the last move. Reused names must still make an
  // exact folder. New private folders were claimed by an exclusive make_dir in this intent.
  run.listings.forget();
  index_private_names(run, next);
  for (const auto& p : next.packages) {
    // A carried package is not this run's placement: its records and files are as they were (ADR 0313).
    if (p.payload.empty() || run.carried.count(p.id)) continue;
    const auto files = files_in(next, p.payload);
    if (!exact_folder(run, p, files, run.listings))
      throw fs::Error("private payload folder changed before commit: " + p.payload, 0);
    for (const File* f : files) {
      const auto shared = run.shared_targets.find(f->path);
      if (shared != run.shared_targets.end()) {
        auto pinned = std::make_unique<fs::StableFile>(run.at(f->path), false);
        if (run.disk.identity(*pinned) != shared->second || !known_names(run, *f, *pinned))
          throw fs::Error("private link has an unverified name before commit: " + f->path, 0);
        run.payload_handles.push_back(std::move(pinned));
      }
      if (!check_payload(run, *f, false))
        throw fs::Error("private payload file changed before commit: " + f->path, 0);
    }
  }
}

void fresh_payload(Run& run, Planned& p, std::uint64_t tx) {
  p.payload.clear();
  p.record.payload = std::string(kPackages) + "/" + p.record.id + "/" +
                     p.record.version.substr(0, kMaxVersionInFolderName) + "_" + std::to_string(tx);
  if (const std::string why = paths::problem(p.record.payload); !why.empty())
    throw PackageProblem("its payload cannot go to " + p.record.payload + ": " + why);
  fs::refuse_links(run.root, std::string(kPackages) + "/" + p.record.id);
  const std::string base = p.record.payload;
  for (unsigned n = 2; fs::stat(run.at(p.record.payload)).exists; ++n) {
    if (n > 65536) throw fs::Error("cannot find an unused private folder beside " + base, 0);
    p.record.payload = base + "-" + std::to_string(n);
  }
  p.stage_payload = true;
}

Planned work_out(Run& run, const planner::Decision& decision, std::size_t index, std::uint64_t tx) {
  const package::Package& pkg = *decision.item.package;
  const manifest::Manifest& m = pkg.manifest;
  Planned p;
  p.index = index;
  p.package = &pkg;
  p.record.id = m.id;
  p.record.version = m.version.text;
  p.record.manifest_sha256 = pkg.manifest_sha256;
  p.record.source = discovery::source_name(decision.item.candidate.source);
  p.record.location = fs::utf8(decision.item.candidate.location);
  p.record.remix = m.remix;
  p.record.session = m.session;
  p.record.requires_remix = m.requires_remix;
  p.record.module_dependencies = m.module_dependencies;
  p.record.reshade = m.reshade;
  bool has_payload = false;
  for (const auto& file : m.files) {
    if (paths::within(file.first, "native/payload")) {
      has_payload = true;
      continue;
    }
    Planned::Root target;
    target.path = file.first.substr(kRootPrefix.size());
    target.package_path = file.first;
    target.info = file.second;
    for (const manifest::RootFile& rf : m.root_files) {
      if (paths::within(target.path, rf.path)) target.policy = rf.policy;
    }
    p.roots.push_back(std::move(target));
  }
  if (has_payload && !reuse_payload(run, p, false)) fresh_payload(run, p, tx);
  return p;
}

enum class Act {
  mount,        // served directly from the selected Workshop archive, no physical file to place
  keep,         // in place as recorded
  keep_edited,  // a create-only file the user changed: theirs, left alone
  adopt,        // already there with the right content, not placed by the loader
  install,      // new (or the loader's copy is gone): extract and place
  replace,      // the loader's copy, unchanged, and the package has a new version
  put_back,     // the loader's copy changed after it placed it: the changed copy is kept, the package's put back (ADR 0035)
  take_over,    // someone else's file is there (or one the loader adopted): kept as the original, the package's placed
  skip,         // create-only and someone else's file is there: kept
  remove,       // the plan no longer has it and it is unchanged: moved aside
  drop,         // the plan no longer has it, but it changed or is gone: no longer tracked
};

struct RootPlan {
  std::size_t planned = kNoPackage;  // position in the planned packages (not for remove and drop)
  std::string path;
  std::string package_path;
  manifest::FileInfo info;        // the version wanted
  const File* current = nullptr;  // the current generation's record
  Act act = Act::install;
  bool create_only = false;
  std::uint64_t mtime = 0;  // adopt, put_back, take_over: the file's time
  // keep: the time found, when only the time changed and the bytes are the ones recorded; the record
  // takes it, so later starts check the file by size and time again instead of reading it (ADR 0392)
  std::optional<std::uint64_t> seen_mtime;
  bool missing = false;     // drop: the file is gone
  bool linked = false;      // drop: its path passes through a link now
  // put_back, take_over: the file in place, and where it goes (journal::kOriginals for the first file
  // the loader displaces at a path, which it puts back later; journal::kEdits otherwise, kept).
  manifest::FileInfo found;
  std::string kept_at;
  bool original = false;
  // take_over: the original's place, when a file the journal does not list already holds it (an
  // uninstall left it there to be put back by hand). It stays as it is.
  std::string stray_original;
};

// The acts that put the package's copy in place.
bool places(Act act) {
  return act == Act::install || act == Act::replace || act == Act::put_back || act == Act::take_over;
}

// Where the file at `path` goes when the loader displaces it (ADR 0035): it becomes the path's
// original unless one is kept already, in which case it is kept as a changed copy.
void displace(Run& run, RootPlan& rp, const Path& target, std::uint64_t tx) {
  fs::refuse_links(run.root, rp.path);
  fs::StableFile source(target);
  const fs::Hash h = source.hash();
  rp.found = {h.size, h.sha256};
  rp.mtime = source.info().mtime;
  const bool kept = std::any_of(run.journal.originals.begin(), run.journal.originals.end(),
                                [&](const File& o) { return fold(o.path) == fold(rp.path); });
  rp.original = rp.act == Act::take_over && !kept;
  const std::string original = std::string(journal::kOriginals) + "/" + rp.path;
  if (rp.original && occupied(run, original)) {
    // The original's place holds a file the journal does not list: an uninstall could not put it
    // back and left it there, then deleted the journal. Never overwritten, and it must not fail this
    // deployment and every later one: the file found now is kept as a changed copy instead (R19 M5).
    rp.original = false;
    rp.stray_original = original;
  }
  rp.kept_at = rp.original ? original : free_edits_path(run, tx, rp.path);
}

// What happens to one root file of the plan. Throws PackageProblem if its package cannot place it.
RootPlan decide(Run& run, const Planned::Root& r, const File* current, std::uint64_t tx) {
  RootPlan rp;
  rp.path = r.path;
  rp.package_path = r.package_path;
  rp.info = r.info;
  rp.current = current;
  run.refuse_links(r.path);
  for (const std::string& dir : ancestors(r.path)) {
    const fs::Stat above = run.stat(dir);
    if (!above.exists) break;
    if (!above.directory) throw PackageProblem(dir + " is a file, so " + r.path + " cannot be placed");
  }
  const Path target = run.at(r.path);
  const fs::Stat s = run.stat(r.path);
  if (s.exists && (s.directory || s.link)) throw PackageProblem(r.path + " exists as a folder or a link");
  // A replace-owned path holds the package's file (ADR 0035): whatever else is found there is kept
  // aside and the package's copy goes in. Create-only files belong to the user once they exist.
  const bool create_only = r.policy == manifest::Policy::create_only;
  rp.create_only = create_only;
  if (!s.exists) {
    rp.act = Act::install;
  } else if (current) {
    if (current->sha256 == r.info.sha256) {
      bool same = s.size == current->size && s.mtime == current->mtime;
      if (!same && s.size == current->size) {
        try {
          rp.seen_mtime = same_bytes_since(run, r.path, *current);
          same = rp.seen_mtime.has_value();
        } catch (const fs::Error&) {
          same = unchanged(run, r.path, *current, true);  // open for writing elsewhere: read it as before
        }
      }
      if (same) {
        rp.act = Act::keep;
      } else {
        rp.act = create_only ? Act::keep_edited : current->adopted ? Act::take_over : Act::put_back;
      }
    } else if (create_only) {
      rp.act = Act::keep;  // never replaced, not even by a new version
    } else if (current->adopted) {
      rp.act = Act::take_over;  // the user's file, which the package no longer matches
    } else if (auto held = hold_unchanged(run, r.path, *current)) {
      rp.act = Act::replace;  // as placed, by size and time; held closed to writers until it moves (ADR 0392)
      run.held_moves[r.path] = std::move(held);
    } else {
      rp.act = unchanged(run, r.path, *current, true) ? Act::replace : Act::put_back;
    }
  } else {
    fs::refuse_links(run.root, r.path);
    if (fs::hash_file(target).sha256 == r.info.sha256) {
      rp.act = Act::adopt;
      rp.mtime = fs::stat(target).mtime;
    } else {
      rp.act = create_only ? Act::skip : Act::take_over;
    }
  }
  if (rp.act == Act::put_back || rp.act == Act::take_over) displace(run, rp, target, tx);
  return rp;
}

// Decides every root file: the plan's, and the current generation's that the plan no longer has.
std::vector<RootPlan> check_roots(Run& run, const std::vector<Planned>& planned, std::uint64_t tx,
                                  const std::set<std::string>& carried) {
  std::map<std::string, const File*> current;
  if (run.journal.current) {
    for (const File& f : run.journal.current->files) {
      if (!is_payload(f.path)) current.emplace(fold(f.path), &f);
    }
  }
  std::vector<RootPlan> out;
  std::set<std::string> wanted;
  for (std::size_t i = 0; i < planned.size(); ++i) {
    for (const Planned::Root& r : planned[i].roots) {
      const std::string key = fold(r.path);
      wanted.insert(key);
      const auto found = current.find(key);
      try {
        RootPlan rp = decide(run, r, found == current.end() ? nullptr : found->second, tx);
        rp.planned = i;
        out.push_back(std::move(rp));
      } catch (const PackageProblem& e) {
        throw Broken{planned[i].index, e.what()};
      } catch (const fs::Error& e) {
        if (e.code()) throw fs::Error(r.path + " could not be checked. The next start will try again (" +
                                     std::string(e.what()) + ")", e.code());
        throw Broken{planned[i].index, e.what()};
      }
    }
  }
  if (run.journal.current) {
    for (const File& f : run.journal.current->files) {
      // A carried-forward package's files stay exactly as they are (ADR 0313).
      if (is_payload(f.path) || wanted.count(fold(f.path)) || carried.count(f.package)) continue;
      RootPlan rp;
      rp.path = f.path;
      rp.current = &f;
      rp.info = {f.size, f.sha256};
      rp.linked = through_link(run, f.path);
      rp.missing = !rp.linked && !run.stat(f.path).exists;
      if (rp.linked || rp.missing || f.adopted) {
        rp.act = Act::drop;
      } else if (auto held = hold_unchanged(run, f.path, f)) {
        // As placed, by size and time: moved aside without being read, held closed to writers until
        // it moves. Its bytes are read only if it is ever deleted (collect) (ADR 0392).
        rp.act = Act::remove;
        run.held_moves[f.path] = std::move(held);
      } else {
        rp.act = unchanged(run, f.path, f, true) ? Act::remove : Act::drop;
      }
      out.push_back(std::move(rp));
    }
  }
  return out;
}

std::string workshop_item(const journal::Package& p) {
  return fs::utf8(fs::join({}, p.location).lexically_normal().parent_path().filename());
}

std::uint64_t add_size(std::uint64_t a, std::uint64_t b) {
  return a > std::numeric_limits<std::uint64_t>::max() - b ? std::numeric_limits<std::uint64_t>::max() : a + b;
}

// An enhancement still participates in ordinary package selection, path overlap and collision checks.
// Only its verified direct members leave the staging plan. Never trust a journal as an archive index.
struct Mounts {
  std::shared_ptr<enhancements::Registry> registry;
  // Names that can go after commit instead of becoming another copy in previous_backup.
  // A changed previous version, unlike identical bytes of the same package, still needs its copy.
  std::map<std::string, std::string> redundant;  // folded path -> hash
  std::size_t moving = 0;  // already missing names need pruning but never create a move
  std::map<std::string, std::unique_ptr<fs::StableFile>> pinned;

  void publish(Run& run) {
    if (!registry || !registry->count()) return;
    run.note(std::string(run.dry_run ? "Would mount " : "Mounted ") + std::to_string(registry->count()) +
             " enhancement files (" + std::to_string(registry->bytes()) + " bytes) directly from " +
             std::to_string(registry->archives()) + " Workshop archives");
    run.report.mounts = std::move(registry);
  }
};

Mounts prepare_mounts(Run& run, const planner::Plan& plan, const std::vector<Planned>& planned,
                      std::vector<RootPlan>& roots, const legacy::Migration& migration, bool same_set, std::uint64_t tx) {
  Mounts result;
  if (planned.empty() || !enhancements::supported(plan)) return result;
  std::set<std::string> protected_paths;
  // The loader puts a preserved original back when its physical record goes. Do not make an
  // invisible file compete with that original, a legacy restoration or a player's edit.
  for (const File& f : run.journal.originals) protected_paths.insert(fold(f.path));
  for (const auto& f : migration.files) protected_paths.insert(fold(f.path));
  // Different Workshop items can publish the same manifest. Only the same item's
  // current subscription is evidence that its rollback bytes are reproducible.
  struct Source { std::string item, manifest; };
  const auto sources = [](const std::optional<Generation>& generation) {
    std::map<std::string, Source> by_id;
    if (generation) {
      for (const auto& p : generation->packages)
        if (p.source == "workshop") by_id.emplace(p.id, Source{workshop_item(p), p.manifest_sha256});
    }
    return by_id;
  };
  const auto installed = sources(run.journal.current);
  const auto previous = sources(run.journal.previous);
  // A storage-only repair must preserve the existing rollback target. If another manifest
  // still uses the same physical entry, leave it there until that rollback target changes.
  std::map<std::string, const File*> shared;
  if (same_set && run.journal.previous) {
    for (const auto& f : run.journal.previous->files) if (!is_payload(f.path)) shared.emplace(fold(f.path), &f);
  }
  const bool was_capable = run.journal.current && enhancements::supported(*run.journal.current);
  // Include the installed copies in the initial estimate. Reading 100 GiB of
  // existing files can take as long as checking the incoming Workshop archives.
  std::uint64_t estimate = 0;
  if (run.progress && !run.dry_run) {
    for (const auto& r : roots) {
      if (r.planned == kNoPackage || r.create_only || (r.act != Act::install && r.act != Act::keep && r.act != Act::replace)) continue;
      const auto& candidate = plan.decisions[planned[r.planned].index].item.candidate;
      if (!candidate.content_only || !enhancements::mount_path(r.path)) continue;
      estimate = add_size(estimate, r.info.size);
      if (r.current && r.act != Act::install) estimate = add_size(estimate, r.current->size);
    }
  }
  // A first mount can verify many GiB, even with nothing to unpack. Keep that
  // progress separate from staging, including when the planner retries a package.
  struct VerifyProgress {
    Progress* sink;
    std::uint64_t previous_done = 0, previous_total = 0;
    std::uint32_t previous_phase = 0;
    VerifyProgress(Progress* p, std::uint64_t total) : sink(p) {
      if (!sink) return;
      previous_done = sink->done.exchange(0);
      previous_total = sink->total.exchange(total);
      previous_phase = sink->phase.exchange(Progress::verifying);
    }
    ~VerifyProgress() {
      if (!sink) return;
      sink->done.store(previous_done);
      sink->total.store(previous_total);
      sink->phase.store(previous_phase);
    }
  } verification(estimate ? run.progress : nullptr, estimate);
  std::uint64_t verify_total = 0;
  std::vector<std::vector<std::string>> members(planned.size());
  for (RootPlan& r : roots) {
    if (r.planned == kNoPackage || r.create_only || (r.act != Act::install && r.act != Act::keep && r.act != Act::replace)) continue;
    const Planned& p = planned[r.planned];
    const auto& decision = plan.decisions[p.index];
    if (!enhancements::eligible(decision, r.path)) continue;
    const std::string key = fold(r.path);
    if (protected_paths.count(key)) continue;
    const auto owner = installed.find(p.record.id);
    const bool from_workshop = owner != installed.end() && owner->second.item == decision.item.candidate.label;
    if (r.current && (r.current->adopted || r.current->package != p.record.id || !from_workshop)) continue;
    // An unchanged mounted entry already passed the reader's format checks. The registry
    // still verifies the current archive's identity and contents on every planning pass.
    const bool warm = !r.current && was_capable && from_workshop && owner->second.manifest == p.record.manifest_sha256;
    if (!warm && !enhancements::direct_shape(decision, r.path)) continue;
    if (r.current) {
      const auto other = shared.find(key);
      if (other != shared.end() && other->second->sha256 == r.current->sha256) {
        auto old = previous.find(other->second->package);
        if (old == previous.end() || old->first != p.record.id || old->second.item != decision.item.candidate.label ||
            old->second.manifest != p.record.manifest_sha256) continue;
      }
      const bool identical = r.info.sha256 == r.current->sha256 && owner->second.manifest == p.record.manifest_sha256;
      if (r.act == Act::install) {
        // Already missing. No physical copy to retire and no rollback copy to claim.
        if (identical) result.redundant.emplace(key, r.current->sha256);
        r.act = Act::drop;
        r.missing = true;
      } else {
        // This is a one-time conversion of a real file. Verify its bytes even when size
        // and time match, and keep this very file closed to writers until the rename.
        const auto held = run.held_moves.find(r.path);
        auto opened = held == run.held_moves.end() ? hold_unchanged(run, r.path, *r.current) : nullptr;
        auto* file = held == run.held_moves.end() ? opened.get() : held->second.get();
        if (!file || file->info().readonly) continue;
        const auto checked = file->hash();
        if (verification.sink) verification.sink->done.fetch_add(r.current->size, std::memory_order_relaxed);
        if (checked.sha256 != r.current->sha256) {
          // Size and time survived an edit. Never move this file under the old journal
          // hash. Re-enter the ordinary edit preservation path with the actual bytes.
          if (opened) opened.reset();
          else run.held_moves.erase(held);
          r.act = Act::put_back;
          displace(run, r, run.at(r.path), tx);
          continue;
        }
        if (opened) result.pinned.emplace(r.path, std::move(opened));
        if (identical) {
          result.redundant.emplace(key, r.current->sha256);
          ++result.moving;
        }
        r.act = Act::remove;  // the existing transaction moves it aside, undo can put it back
      }
    } else {
      r.act = Act::mount;
    }
    members[r.planned].push_back(r.path);
    verify_total = add_size(verify_total, r.info.size);
  }
  if (verification.sink) {
    verification.sink->total.store(add_size(verification.sink->done.load(), verify_total));
  }
  for (std::size_t i = 0; i < members.size(); ++i) {
    if (members[i].empty()) {
      // Positive evidence that even a Lua-only, wrapped or explicitly allowed
      // Workshop package has a complete physical rollback after Steam updates it.
      if (!run.dry_run && enhancements::rollback_candidate(planned[i].record)) {
        try {
          enhancements::preserve_inventory(run.root, *planned[i].package);
        } catch (const std::runtime_error& e) {
          run.note(planned[i].record.id + ": rollback may require its original Workshop archive (" + e.what() + ")");
        }
      }
      continue;
    }
    if (!result.registry) result.registry = std::make_shared<enhancements::Registry>();
    const auto index = planned[i].index;
    try {
      result.registry->add(plan.decisions[index], members[i], run.root, run.dry_run,
                           verification.sink ? &verification.sink->done : nullptr);
    } catch (const std::runtime_error& e) {
      throw Broken{index, e.what()};
    }
  }
  return result;
}

std::vector<std::string> notes_for(const std::vector<RootPlan>& roots) {
  std::vector<std::string> notes;
  for (const RootPlan& r : roots) {
    if (r.act == Act::keep_edited) {
      notes.push_back(r.path + ": changed after the loader created it; left as it is (create-only)");
    } else if (r.act == Act::put_back) {
      notes.push_back(r.path + ": changed after the loader placed it; the package's copy is back, and the changed one is kept at " +
                      r.kept_at);
    } else if (r.act == Act::take_over && r.original) {
      notes.push_back(r.path + ": was there before the loader; kept at " + r.kept_at +
                      " and put back once the loader no longer manages this path (uninstall)");
    } else if (r.act == Act::take_over && !r.stray_original.empty()) {
      notes.push_back(r.path + ": was in the package's way; kept at " + r.kept_at + ", because " + r.stray_original +
                      " already holds an older file the loader no longer tracks (it stays there: put it back by hand "
                      "if you want it)");
    } else if (r.act == Act::take_over) {
      notes.push_back(r.path + ": was in the package's way; kept at " + r.kept_at +
                      " (the file the loader found here first stays the one it puts back)");
    } else if (r.act == Act::skip) {
      notes.push_back(r.path + ": already there; the existing file is kept (create-only)");
    } else if (r.act == Act::drop && r.linked) {
      notes.push_back(r.path + ": not removed, because its path now passes through a link; the loader no longer tracks it");
    } else if (r.act == Act::drop && !r.current->adopted) {
      notes.push_back(r.path + (r.missing ? ": already gone" : ": left in place; it changed after the loader placed it"));
    }
  }
  return notes;
}

// The files of a package that must be extracted (a new payload folder, new and replaced root
// files): folded package path -> staging path.
std::map<std::string, std::string> staging_targets(const Planned& p, std::size_t position, const std::vector<RootPlan>& roots,
                                                   std::uint64_t tx) {
  const std::string base = staging_base(tx, p.index);
  std::map<std::string, std::string> targets;
  if (p.stage_payload) {
    for (const auto& file : p.package->manifest.files) {
      if (paths::within(file.first, "native/payload")) {
        targets.emplace(fold(file.first), base + "/payload/" + file.first.substr(kPayloadPrefix.size()));
      }
    }
  }
  for (const RootPlan& r : roots) {
    if (r.planned == position && places(r.act)) targets.emplace(fold(r.package_path), base + "/root/" + r.path);
  }
  return targets;
}

// Successful links are disposable staging entries until their normal journaled file moves.
void link_unchanged(Run& run, const Planned& p, std::uint64_t tx, StagedFiles& done) {
  if (!p.stage_payload || !run.try_links) return;
  std::map<std::string, std::vector<const File*>> held;
  for (const Generation* gen : {generation(run.journal.current), generation(run.journal.previous)}) {
    if (!gen) continue;
    for (const journal::Package& kept : gen->packages) {
      if (kept.id != p.record.id || !private_folder(kept)) continue;
      for (const File* f : files_in(*gen, kept.payload)) {
        if (!f->adopted && f->package == kept.id && f->path.starts_with(kept.payload + "/"))
          held[f->path.substr(kept.payload.size() + 1)].push_back(f);
      }
    }
  }
  for (const auto& [path, info] : p.package->manifest.files) {
    if (!paths::within(path, "native/payload")) continue;
    const auto candidates = held.find(path.substr(kPayloadPrefix.size()));
    const auto key = fold(path);
    if (candidates == held.end() || done.count(key)) continue;
    // Keep a proposed link separate from the extraction destination. Even a filesystem that
    // creates a name and then reports failure cannot obstruct extraction of the archive bytes.
    const std::string to = staging_base(tx, p.index) + "/links/" + path.substr(kPayloadPrefix.size());
    for (const File* f : candidates->second) {
      if (f->size != info.size || f->sha256 != info.sha256) continue;
      bool linking = false;
      try {
        if (!check_payload(run, *f, true, true)) continue;
        auto proof = std::move(run.payload_handles.back());
        run.payload_handles.pop_back();
        make_parents(run, to);
        fs::Parents parents(run.root);
        parents.pin(run.at(f->path));
        parents.pin(run.at(to));
        linking = true;
        run.disk.link(run.at(f->path), run.at(to));
        linking = false;
        fs::StableFile linked(run.at(to));
        if (!placed(linked.info(), *f) || run.disk.identity(linked) != run.disk.identity(*proof))
          throw fs::Error("the proposed link differs from its verified source: " + to, 0);
        run.private_names[{f->package, f->sha256}].insert(to);
        run.staged_links.emplace(to, std::move(proof));
      } catch (const fs::Error& e) {
        sharing_unavailable(run, e, linking);
        if (!run.try_links) return;
        break;  // the archive supplies this file; subsequent files can still link
      }
      done.emplace(key, Staged{to, f->sha256, f->size, f->mtime});
      break;
    }
  }
}

// Declared sizes are untrusted: a manifest and an archive index may each say up to 2^63 - 1 bytes per
// file, so sums saturate instead of wrapping around to a size that passes the space check (NLCORE-05).
using Space = fs::Space;

void remember_space_failure(Run& run, const SpaceFailure& failure) noexcept {
  if (!run.report.space_failure || !run.report.space_failure->runtime_too_large)
    run.report.space_failure = failure;
}

void check_package_capacity(Run& run, const Planned& p, const std::optional<Space>& space, std::uint64_t own) {
  if (!space || !own) return;
  const bool runtime = p.record.remix.has_value();
  if (own <= space->total && (!runtime || kSpareBytes <= space->total - own)) return;
  if (runtime) remember_space_failure(run, {true, 0, own, space->available, kSpareBytes, space->total, true});
  throw Broken{p.index, "its files declare " + std::to_string(own >> 20) +
      (runtime ? " MiB and the loader must reserve 64 MiB, more than this disk holds (" :
                 " MiB, more than this disk holds (") + std::to_string(space->total >> 20) + " MiB)"};
}

void record_space_error(Run& run, DWORD code) noexcept {
  if (code != ERROR_DISK_FULL && code != ERROR_HANDLE_DISK_FULL) return;
  auto figures = run.staging_space;
  figures.windows_error = code;
  figures.reserve = kSpareBytes;
  figures.available.reset();  // preflight space can be stale after a failed write
  try {
    if (const auto space = run.disk.space(run.root)) {
      figures.available = space->available;
      figures.capacity = space->total;
    }
  } catch (...) { }  // a diagnostic must never interrupt the transaction's undo
  remember_space_failure(run, figures);
}

// The check of every planning pass, links already made: what still has to be unpacked (a refused
// link included) against what is free. The refusal text is the companion's interface.
void ensure_space(Run& run, const std::optional<Space>& space, std::uint64_t needed) {
  run.staging_space.staging = needed;
  run.staging_space.reserve = kSpareBytes;
  if (space) run.staging_space.capacity = space->total;
  if (!needed || !space) return;  // nothing new, or cannot tell: go ahead
  if (space->available < needed || space->available - needed < kSpareBytes) {
    run.staging_space.available = space->available;
    remember_space_failure(run, run.staging_space);
    throw std::runtime_error("not enough free disk space: the new files need " + std::to_string(needed >> 20) + " MiB and " +
                             std::to_string(kSpareBytes >> 20) + " MiB should stay free, but only " +
                             std::to_string(space->available >> 20) + " MiB are free");
  }
}

// The active packages of a plan as a comparable set, like package_set() for a generation.
std::vector<std::string> plan_set(const planner::Plan& plan) {
  std::vector<std::string> out;
  for (const planner::Decision& d : plan.decisions) {
    if (d.active && d.item.package) out.push_back(d.item.package->manifest.id + "@" + d.item.package->manifest_sha256);
  }
  std::sort(out.begin(), out.end());
  return out;
}

void report_skipped(Report& report, const planner::Plan& plan) {
  for (const planner::Decision& d : plan.decisions) {
    if (d.active) continue;
    report.skipped.push_back({std::string(discovery::source_name(d.item.candidate.source)) + " \"" + d.item.candidate.label + "\"",
                              d.reason});
  }
}

// The legacy migration of an RTX apply (ADR 0042), planned read-only. A file the current generation
// placed is the loader's; one it only adopted (found with the package's content by an RTX-off
// deployment or loader 0.7.0) can still be part of the former installation, so it is planned like the
// rest. A migration that cannot be planned never stops the packages: they deploy as they did before
// loader 0.8.0, the installation stays as it is, and the next apply plans it again.
legacy::Migration plan_migration(Run& run, std::uint64_t tx) {
  try {
    std::set<std::string> owned;
    if (run.journal.current) {
      for (const File& f : run.journal.current->files) {
        if (!f.adopted) owned.insert(fold(f.path));
      }
    }
    legacy::Migration migration = legacy::plan(run.root, owned, tx, run.legacy_source, *run.legacy_catalog);
    if (!migration.archive.empty()) {
      // An earlier RTX-off deployment may already have displaced old addon files as normal
      // uninstall originals. Move those copies into the permanent migration archive too, or a
      // later uninstall would revive part of the former installation.
      for (const File& original : run.journal.originals) {
        if (!legacy::installed_path(original.path)) continue;
        const std::string from = std::string(journal::kOriginals) + "/" + original.path;
        if (!through_link(run, from) && unchanged(run, from, original, true)) {
          migration.files.push_back({from, {original.sha256, original.size}, {}, {}, original.path});
        }
      }
    }
    return migration;
  } catch (const std::exception& e) {
    legacy::Migration none;
    none.notes.push_back(std::string("the previous RTX Remix installation is left as it is for now (") + e.what() +
                         "); the packages are deployed without migrating it, and the next start tries again");
    return none;
  }
}

// Why carrying `carried` forward is not safe with this plan: a package of the same id planned from
// another source, or a planned root file where a carried package has one. The generation is then
// kept as before, and the withdrawal waits for the next start (ADR 0313).
std::optional<std::string> carry_conflict(const Generation& current, const planner::Plan& plan,
                                          const std::set<std::string>& carried) {
  if (carried.empty()) return std::string("no package to carry forward");
  std::set<std::string> held;
  for (const File& f : current.files) if (carried.count(f.package)) held.insert(fold(f.path));
  bool carried_runtime = false, carried_reshade = false;
  for (const journal::Package& p : current.packages) {
    if (!carried.count(p.id)) continue;
    carried_runtime = carried_runtime || p.remix.has_value();
    carried_reshade = carried_reshade || p.reshade.has_value();
  }
  for (const planner::Decision& d : plan.decisions) {
    if (!d.active || !d.item.package) continue;
    const manifest::Manifest& m = d.item.package->manifest;
    if (carried.count(m.id)) return m.id + " is also planned from another source";
    // A generation has at most one runtime and one ReShade package.
    if (carried_runtime && m.remix) return m.id + " is a runtime, and a carried-forward package is one too";
    if (carried_reshade && m.reshade) return m.id + " brings ReShade, and a carried-forward package does too";
    for (const auto& file : m.files) {
      if (!paths::within(file.first, "native/root")) continue;
      const std::string target = file.first.substr(kRootPrefix.size());
      if (held.count(fold(target))) return m.id + " would place " + target + ", which a carried-forward package holds";
    }
  }
  return std::nullopt;
}

// One planning pass of apply. Throws Broken to have a package re-planned as broken. `release_hold`:
// a rollback's hold is in place and the plan no longer names the packages it came from, so the hold
// ends with this run, which therefore writes the journal even when it changes nothing else.
// Kept files whose time changed while their bytes did not: the current generation's records, and the
// previous generation's records of the same files in place, take the time found (ADR 0392). Returns
// how many files had it.
std::size_t refresh_times(Journal& journal, const std::vector<RootPlan>& roots) {
  std::map<std::string, std::uint64_t> seen;  // folded path @ SHA-256 -> the time found
  for (const RootPlan& r : roots) {
    if (r.act == Act::keep && r.seen_mtime && r.current) seen[fold(r.path) + "@" + r.current->sha256] = *r.seen_mtime;
  }
  if (seen.empty()) return 0;
  for (std::optional<Generation>* g : {&journal.current, &journal.previous}) {
    if (!*g) continue;
    for (File& f : (*g)->files) {
      const auto found = is_payload(f.path) ? seen.end() : seen.find(fold(f.path) + "@" + f.sha256);
      if (found != seen.end()) f.mtime = found->second;
    }
  }
  return seen.size();
}

// Packages deployed as they are whose archive moved (a new name, the other layout of ADR 0391, another source): their
// records take the place and source the plan found, so what reads the journal finds the archive and applies the
// source's rules (ADR 0392). Returns how many records changed.
std::size_t refresh_locations(Journal& journal, const std::vector<Planned>& planned) {
  if (!journal.current) return 0;
  std::size_t changed = 0;
  for (const Planned& p : planned) {
    for (journal::Package& c : journal.current->packages) {
      if (c.id != p.record.id || c.manifest_sha256 != p.record.manifest_sha256) continue;
      if (c.location == p.record.location && c.source == p.record.source) continue;
      c.location = p.record.location;
      c.source = p.record.source;
      ++changed;
    }
  }
  return changed;
}

// Root files the plan places that the rollback copy holds byte for byte (a package an account switch
// withdrew and wants again, an update undone): moved back from there instead of unpacked again
// (ADR 0392). The caller asks only when this run drops the previous generation anyway, so no rollback
// target loses its copy. Each file is checked by its recorded size and time and held closed to writers
// until it moves; one that fails the check is unpacked as before.
void take_back(Run& run, const std::vector<Planned>& planned, const std::vector<RootPlan>& roots, StagedByPackage& staged) {
  if (!run.journal.previous || run.journal.previous_backup.empty()) return;
  std::set<std::string> in_place;  // the current generation's files: a previous file among them was not moved aside
  if (run.journal.current) {
    for (const File& f : run.journal.current->files) in_place.insert(fold(f.path) + "@" + f.sha256);
  }
  std::map<std::string, const File*> aside;  // folded path @ SHA-256 -> the previous generation's record
  for (const File& f : run.journal.previous->files) {
    const std::string key = fold(f.path) + "@" + f.sha256;
    if (!f.adopted && !is_payload(f.path) && !in_place.count(key)) aside.emplace(key, &f);
  }
  if (aside.empty()) return;
  for (const RootPlan& r : roots) {
    if (!places(r.act) || r.planned == kNoPackage) continue;
    const auto found = aside.find(fold(r.path) + "@" + r.info.sha256);
    if (found == aside.end()) continue;
    StagedFiles& done = staged[planned[r.planned].index];
    const std::string key = fold(r.package_path);
    if (done.count(key)) continue;
    const File& kept = *found->second;
    const std::string from = run.journal.previous_backup + "/" + kept.path;
    auto held = hold_unchanged(run, from, kept);
    if (!held) continue;
    done.emplace(key, Staged{from, kept.sha256, kept.size, kept.mtime});
    run.held_moves[from] = std::move(held);
    ++run.taken_back_files;
    run.taken_back_bytes += kept.size;
  }
}

void deploy_plan(Run& run, const planner::Plan& plan, std::uint64_t tx, StagedByPackage& staged, bool release_hold,
                 const std::set<std::string>& carried = {}, bool withdraw_only = false) {
  run.staging_space = {};
  run.report.carried = !carried.empty() || withdraw_only;
  run.carried = carried;
  run.staging_space.installing_runtime = plan.runtime() != nullptr;
  run.payload_handles.clear();
  run.shared_targets.clear();
  run.use_listings();  // planning only reads, until the first file is staged
  std::vector<Planned> planned;
  // Withdrawing only (a rollback's hold stays): nothing of the plan is deployed (ADR 0313).
  for (std::size_t i = 0; i < plan.decisions.size() && !withdraw_only; ++i) {
    if (!plan.decisions[i].active) continue;
    try {
      planned.push_back(work_out(run, plan.decisions[i], i, tx));
    } catch (const PackageProblem& e) {
      throw Broken{i, e.what()};
    }
  }
  std::vector<RootPlan> roots = check_roots(run, planned, tx, carried);
  const std::size_t refreshed = run.dry_run ? 0 : refresh_times(run.journal, roots);
  if (refreshed) {
    run.note(std::to_string(refreshed) + " files have the bytes the loader placed but a new time; their records take it, "
             "so later starts check them by size and time again instead of reading them");
  }
  legacy::Migration migration;
  if (!withdraw_only && std::any_of(plan.decisions.begin(), plan.decisions.end(),
                  [](const planner::Decision& d) { return d.active && d.activate_runtime; })) {
    migration = plan_migration(run, tx);
    // A carried-forward package's files are never archived; the migration waits for its next run.
    const bool touches_carried = run.journal.current && std::any_of(migration.files.begin(), migration.files.end(),
        [&](const legacy::SavedFile& saved) {
          return std::any_of(run.journal.current->files.begin(), run.journal.current->files.end(), [&](const File& f) {
            return carried.count(f.package) && fold(f.path) == fold(saved.path);
          });
        });
    if (touches_carried) {
      migration = {};
      migration.notes.push_back("the previous RTX Remix installation is left as it is while a package is carried forward; "
                                "the next start migrates it");
    }
    // Archiving a legacy file is permanent. It must not become a normal original that uninstall
    // puts back, which would silently re-enable the former RTX installation, nor stay adopted, which
    // uninstall leaves in place: the package's copy goes in as the loader's own.
    for (auto& r : roots) {
      if (r.planned != kNoPackage && (!r.current || r.current->adopted) &&
          std::any_of(migration.files.begin(), migration.files.end(),
                      [&](const legacy::SavedFile& f) { return fold(f.path) == fold(r.path); })) {
        r.act = Act::install;
        r.original = false;
        r.kept_at.clear();
      }
    }
  }
  const Generation none;
  const Generation& cur = run.journal.current ? *run.journal.current : none;
  // Carried forward (ADR 0313): a current package whose source is unavailable keeps its record and
  // every file record as they are, in the next generation too; nothing of it is staged or moved.
  const auto add_carried = [&](std::vector<journal::Package>& out) {
    for (const journal::Package& p : cur.packages) if (carried.count(p.id)) out.push_back(p);
  };
  std::vector<journal::Package> records;
  for (const Planned& p : planned) records.push_back(p.record);
  add_carried(records);
  const auto wanted = package_set(records);
  const bool same_set = wanted == package_set(cur.packages);
  auto mounts = prepare_mounts(run, plan, planned, roots, migration, same_set, tx);
  std::vector<std::string> notes = notes_for(roots);
  append(notes, migration.notes);
  for (const journal::Package& p : cur.packages) {
    if (carried.count(p.id))
      notes.push_back(p.id + " " + p.version + ": carried forward unchanged while its source is unavailable");
  }
  // The rollback copy of a package whose Workshop item Steam no longer records goes too (ADR 0313).
  const std::set<std::string> pruned = run.journal.previous
      ? startup::unsubscribed_previous(*run.journal.previous, cur, plan) : std::set<std::string>{};
  for (const std::string& id : pruned) {
    notes.push_back(id + ": its Workshop item was unsubscribed, so its rollback copy is deleted");
  }
  // A package removed because its Workshop item was unsubscribed keeps no rollback copy (ADR 0025).
  const std::set<std::string> unsubscribed = startup::unsubscribed_packages(cur, plan);
  for (const journal::Package& p : cur.packages) {
    if (unsubscribed.count(p.id)) {
      notes.push_back(p.id + " " + p.version + ": its Workshop item was unsubscribed, so its files are deleted (no copy is kept for a rollback)");
    }
  }

  bool work = !migration.files.empty() || std::any_of(roots.begin(), roots.end(), [](const RootPlan& r) {
    return places(r.act) || r.act == Act::remove || r.act == Act::adopt || r.act == Act::drop;
  });
  for (const Planned& p : planned) {
    const auto same = std::find_if(cur.packages.begin(), cur.packages.end(), [&](const journal::Package& c) { return c.id == p.record.id; });
    if (p.stage_payload || same == cur.packages.end() || same->payload != p.record.payload) work = true;
  }
  if (!work && same_set) {
    const std::size_t relocated = run.dry_run ? 0 : refresh_locations(run.journal, planned);
    if (relocated) run.note(std::to_string(relocated) + " packages are deployed as they are from an archive in another place; their records follow it");
    run.report.outcome = "unchanged";
    run.report.generation = cur.number;
    list_packages(run.report, cur.packages);
    append(run.report.notes, notes);
    if (!pruned.empty()) {
      // The current generation stays; only the previous one loses those packages, in a transaction
      // of its own (no step: the intent, then the commit record), and the clean-up after the commit
      // deletes their files that no generation refers to any more, unchanged ones only.
      Journal next = run.journal;
      prune_previous(next, pruned);
      if (release_hold) next.hold.reset();
      next.loader = std::string(nl::version());
      next.next = tx + 1;
      append(next.retired, retired_after(run.journal, {}, next, {}));
      for (const File& f : next.retired) {
        if (std::none_of(run.journal.retired.begin(), run.journal.retired.end(),
                         [&](const File& r) { return fold(r.path) == fold(f.path); }))
          run.report.changes.push_back({"delete", f.path});
      }
      if (run.dry_run) {
        run.report.outcome = "planned";
        mounts.publish(run);
        return;
      }
      if (!transact(run, std::move(next), {}, tx, "apply")) return;
      if (release_hold) run.note("the hold after the rollback has ended: the planned packages are no longer the ones it rolled back from");
      finish(run);
      mounts.publish(run);
      return;
    }
    if (release_hold && !run.dry_run) {
      run.journal.hold.reset();
      journal::save(run.disk, run.root, run.journal);
      run.note("the hold after the rollback has ended: the planned packages are no longer the ones it rolled back from");
    } else if (refreshed || relocated) {
      journal::save(run.disk, run.root, run.journal);
    }
    // An earlier pass of this run staged a package that then failed its checks and was planned
    // without it, which left nothing to do: its bytes go now, not at the next run (NLCORE-02).
    if (!staged.empty() && !run.dry_run) finish(run);
    mounts.publish(run);
    return;
  }

  // A no-op needs only activation's direct size/time checks. A new generation using an old
  // folder needs its actual bytes, even if an edit preserved both of those attributes: a folder
  // another version or an older generation left. A package the current generation has as it is, in
  // the same folder, is the no-op's case and keeps its checks (ADR 0392): another package changed.
  run.listings.forget();
  records.clear();
  for (Planned& p : planned) {
    const bool as_current = std::any_of(cur.packages.begin(), cur.packages.end(), [&](const journal::Package& c) {
      return c.id == p.record.id && c.manifest_sha256 == p.record.manifest_sha256 && c.payload == p.record.payload;
    });
    if (!p.payload.empty() && !reuse_payload(run, p, !as_current)) fresh_payload(run, p, tx);
    records.push_back(p.record);
  }
  add_carried(records);

  std::vector<Change> changes;
  for (const auto& file : migration.files) {
    changes.push_back({"archive-legacy", file.path});
    if (!file.stock_source.empty()) changes.push_back({"restore-stock", file.path});
  }
  for (const Planned& p : planned) {
    if (p.stage_payload) changes.push_back({"payload", p.record.payload});
  }
  for (const RootPlan& r : roots) {
    if (r.act == Act::install) changes.push_back({"add", r.path});
    if (r.act == Act::replace) changes.push_back({"replace", r.path});
    if (r.act == Act::put_back) changes.push_back({"put-back", r.path});
    if (r.act == Act::take_over) changes.push_back({"take-over", r.path});
    if (r.act == Act::remove) changes.push_back({"remove", r.path});
    if (r.act == Act::adopt) changes.push_back({"adopt", r.path});
  }
  if (run.dry_run) {
    run.report.outcome = "planned";
    run.report.generation = cur.number;
    list_packages(run.report, records);
    append(run.report.changes, changes);
    append(run.report.notes, notes);
    mounts.publish(run);
    return;
  }

  // Extract everything new. Every check happens here, before anything in place changes. Payload files
  // an intact payload folder already holds are linked from there first, and not extracted (ADR 0312).
  std::vector<std::map<std::string, std::string>> targets;
  std::uint64_t needed = 0;
  const bool known_volume = run.disk.space(run.root).has_value();
  if (!known_volume) {
    run.try_links = false;
    run.note("volume space information unavailable; staging by extraction with the filesystem's write checks");
  }
  if (!same_set) take_back(run, planned, roots, staged);
  for (std::size_t i = 0; i < planned.size(); ++i) {
    targets.push_back(staging_targets(planned[i], i, roots, tx));
    link_unchanged(run, planned[i], tx, staged[planned[i].index]);
  }
  // Link errors, including partial success, are now known. Charge every unlinked file and
  // query the space left after creating the links. The reserve and saturated sums still apply.
  const auto space = run.disk.space(run.root);
  if (!space && known_volume)
    run.note("volume space information became unavailable; extracting remaining files with the filesystem's write checks");
  for (std::size_t i = 0; i < planned.size(); ++i) {
    const StagedFiles& done = staged.at(planned[i].index);
    std::uint64_t own = 0;
    for (const auto& file : planned[i].package->manifest.files) {
      const std::string key = fold(file.first);
      if (targets[i].count(key) && !done.count(key)) own = add_size(own, file.second.size);
    }
    // Net of the links made above, so a refused link's file is charged here like any other.
    check_package_capacity(run, planned[i], space, own);
    needed = add_size(needed, own);
  }
  // The loading window's total: what the packages' files still to unpack hold. A later planning pass
  // (a package re-planned as broken) keeps what is unpacked and adds what it still needs.
  if (run.progress) {
    run.progress->total.store(add_size(run.progress->done.load(std::memory_order_relaxed), needed), std::memory_order_relaxed);
    run.phase(Progress::unpacking);
  }
  for (const auto& file : migration.files) needed = add_size(needed, file.stock.size);
  ensure_space(run, space, needed);
  for (std::size_t i = 0; i < planned.size(); ++i) {
    StagedFiles& done = staged[planned[i].index];
    std::set<std::string> missing;
    for (const auto& target : targets[i]) {
      if (!done.count(target.first)) missing.insert(target.first);
    }
    if (missing.empty()) continue;
    for (const auto& file : planned[i].package->manifest.files) {
      if (missing.count(fold(file.first))) run.report.unpacked_bytes += file.second.size;
    }
    StagingSink sink(run, planned[i].package->manifest, targets[i], done);
    try {
      planned[i].package->contents->extract(missing, sink);
    } catch (const PackageProblem& e) {
      throw Broken{planned[i].index, e.what()};
    } catch (const gma::FormatError& e) {
      throw Broken{planned[i].index, e.what()};
    } catch (const package::Error& e) {
      throw Broken{planned[i].index, e.what()};
    }
  }

  run.phase(Progress::placing);

  // Copy and verify recovery material while originals are still in place. Every write uses the
  // same injectable filesystem as package extraction and transaction steps.
  std::vector<Step> legacy_installs;
  if (!migration.files.empty()) {
    for (const auto& file : migration.files) {
      if (file.stock_source.empty()) continue;
      const std::string stage = std::string(kStaging) + "/" + std::to_string(tx) + "/legacy/stock/" + file.path;
      make_parents(run, stage);
      auto writer = run.disk.create_file(run.at(stage));
      std::ifstream input(fs::long_path(file.stock_source), std::ios::binary);
      if (!input) throw std::runtime_error("cannot read verified legacy stock source");
      std::array<char, 65536> bytes{};
      std::uint64_t copied = 0;
      while (input) {
        input.read(bytes.data(), bytes.size());
        const auto size = static_cast<std::size_t>(input.gcount());
        copied += size;
        if (copied > file.stock.size) throw std::runtime_error("legacy stock source grew while staging");
        if (size) writer->write(bytes.data(), size);
      }
      if (!input.eof()) throw std::runtime_error("cannot finish reading legacy stock source");
      writer->close();
      if (fs::hash_file(run.at(stage)).sha256 != file.stock.sha256)
        throw std::runtime_error("legacy stock source changed while staging");
      legacy_installs.push_back({Step::Op::move, stage, file.path, file.stock.sha256});
    }
    const std::string stage = std::string(kStaging) + "/" + std::to_string(tx) + "/legacy/manifest.json";
    make_parents(run, stage);
    const std::string bytes = legacy::backup_manifest(migration);
    auto writer = run.disk.create_file(run.at(stage));
    writer->write(bytes.data(), bytes.size());
    writer->close();
    legacy_installs.push_back({Step::Op::move, stage, migration.archive + "/manifest.json", sha256::of(bytes)});
    // Neither a player nor another process may change a planned original between scan and commit.
    for (const auto& file : migration.files) {
      fs::refuse_links(run.root, file.path);
      if (fs::hash_file(run.at(file.path)).sha256 != file.before.sha256)
        throw std::runtime_error("legacy file changed while staging: " + file.path);
    }
  }

  // The steps: folders, files moved aside (kept for rollback, unless their package was unsubscribed),
  // then the new files, payload files included, each moved on its own with its hash so that undoing
  // never moves anything else.
  const std::string backup = std::string(kBackup) + "/" + std::to_string(tx);
  std::map<std::string, std::string> make;  // folded -> path; parents sort before their children
  const auto parents_of = [&](std::string_view file) {
    for (const std::string& dir : ancestors(file)) {
      if (!make.count(fold(dir)) && !fs::stat(run.at(dir)).exists) make.emplace(fold(dir), dir);
    }
  };
  std::vector<Step> aside;
  std::vector<Step> displaced;  // files kept as originals or changed copies (ADR 0035), not rollback copies
  std::vector<Step> payload_moves;
  std::vector<Step> installs;
  for (const auto& file : migration.files) {
    const std::string to = migration.archive + "/" + file.path;
    parents_of(to);
    displaced.push_back({Step::Op::move, file.path, to, file.before.sha256});
  }
  for (const auto& step : legacy_installs) parents_of(step.to);
  for (const RootPlan& r : roots) {
    if (r.act == Act::replace || r.act == Act::remove) {
      const std::string to = backup + "/" + r.path;
      parents_of(to);
      aside.push_back({Step::Op::move, r.path, to, r.current->sha256});
    }
    if (r.act == Act::put_back || r.act == Act::take_over) {
      parents_of(r.kept_at);
      displaced.push_back({Step::Op::move, r.path, r.kept_at, r.found.sha256});
    }
    if (places(r.act)) {
      const Staged& s = staged.at(planned[r.planned].index).at(fold(r.package_path));
      parents_of(r.path);
      installs.push_back({Step::Op::move, s.from, r.path, s.sha256});
    }
  }
  for (const Planned& p : planned) {
    if (!p.stage_payload) continue;
    make.emplace(fold(p.record.payload), p.record.payload);  // never merge into a pre-existing folder
    const StagedFiles& done = staged.at(p.index);
    for (const auto& file : p.package->manifest.files) {
      if (!paths::within(file.first, "native/payload")) continue;
      const Staged& s = done.at(fold(file.first));
      const std::string to = p.record.payload + "/" + file.first.substr(kPayloadPrefix.size());
      parents_of(to);  // the payload folder and its subfolders, which the journal then owns
      payload_moves.push_back({Step::Op::move, s.from, to, s.sha256});
    }
  }
  std::vector<Step> steps;
  for (const auto& dir : make) steps.push_back({Step::Op::make_dir, "", dir.second, ""});
  append(steps, aside);
  append(steps, displaced);
  append(steps, legacy_installs);
  append(steps, payload_moves);
  append(steps, installs);

  // The generation they produce.
  Generation next_gen;
  next_gen.number = tx;
  next_gen.packages = records;
  for (const Planned& p : planned) {
    if (p.stage_payload) {
      const StagedFiles& done = staged.at(p.index);
      for (const auto& file : p.package->manifest.files) {
        if (!paths::within(file.first, "native/payload")) continue;
        const Staged& s = done.at(fold(file.first));
        next_gen.files.push_back(
            {p.record.payload + "/" + file.first.substr(kPayloadPrefix.size()), p.record.id, s.sha256, s.size, s.mtime, false});
      }
    } else {
      for (File f : p.payload) {
        f.package = p.record.id;
        next_gen.files.push_back(std::move(f));
      }
    }
  }
  for (const File& f : cur.files) {
    if (carried.count(f.package)) next_gen.files.push_back(f);  // the very records, payload and root
  }
  std::set<std::string> left;  // current files the loader stops tracking because they changed or are gone
  for (const RootPlan& r : roots) {
    switch (r.act) {
      case Act::keep:
      case Act::keep_edited: {
        File f = *r.current;
        f.package = planned[r.planned].record.id;
        next_gen.files.push_back(std::move(f));
        break;
      }
      case Act::adopt:
        next_gen.files.push_back({r.path, planned[r.planned].record.id, r.info.sha256, r.info.size, r.mtime, true});
        break;
      case Act::install:
      case Act::replace:
      case Act::put_back:
      case Act::take_over: {
        const Staged& s = staged.at(planned[r.planned].index).at(fold(r.package_path));
        next_gen.files.push_back({r.path, planned[r.planned].record.id, s.sha256, s.size, s.mtime, false});
        // The loader's earlier copy was gone (or changed), so nothing was kept: the previous
        // generation must not claim it, or a rollback could never be done.
        if ((r.act == Act::install || r.act == Act::put_back) && r.current && !r.current->adopted) left.insert(fold(r.path));
        break;
      }
      case Act::drop:
        if (!r.current->adopted) left.insert(fold(r.path));
        break;
      case Act::mount:
      case Act::skip:
      case Act::remove:
        break;
    }
  }

  Journal next = run.journal;
  next.loader = std::string(nl::version());
  next.next = tx + 1;
  next.current = std::move(next_gen);
  // A repair, including a storage-only change, keeps the existing rollback target.
  const bool repair = same_set && aside.size() == mounts.moving;
  if (!repair) {
    if (run.journal.current) {
      // Without the unsubscribed packages, whose files (moved aside or in payload folders) are then
      // retired like the rest of what no generation refers to.
      Generation prev = *run.journal.current;
      std::erase_if(prev.files, [&](const File& f) {
        return left.count(fold(f.path)) || unsubscribed.count(f.package) || mounts.redundant.count(fold(f.path));
      });
      const std::size_t had = prev.packages.size();
      std::erase_if(prev.packages, [&](const journal::Package& p) { return unsubscribed.count(p.id) > 0; });
      if (prev.packages.empty() && had > 0) {
        next.previous.reset();  // they were all it had: nothing is left to roll back to
      } else {
        next.previous = std::move(prev);
      }
    } else {
      next.previous.reset();
    }
    next.previous_backup = aside.empty() || !next.previous ? std::string() : backup;
  } else {
    prune_previous(next, pruned);
    if (next.previous && !mounts.redundant.empty()) {
      std::erase_if(next.previous->files, [&](const File& f) {
        const auto it = mounts.redundant.find(fold(f.path));
        return it != mounts.redundant.end() && it->second == f.sha256;
      });
    }
  }
  if (!withdraw_only) next.hold.reset();  // withdrawing only keeps the rollback's hold
  next.pending.reset();
  for (const RootPlan& r : roots) {
    if (r.act == Act::take_over && r.original) {
      next.originals.push_back({r.path, planned[r.planned].record.id, r.found.sha256, r.found.size, r.mtime, false});
    }
  }
  std::erase_if(next.originals, [&](const File& original) {
    return std::any_of(migration.files.begin(), migration.files.end(), [&](const legacy::SavedFile& saved) {
      return !saved.restore_target.empty() && fold(saved.restore_target) == fold(original.path);
    });
  });
  for (const auto& dir : make) add_dir(next.dirs, dir.second);
  sort_dirs(next.dirs);
  append(next.retired, retired_after(run.journal, steps, next, left));

  run.held_moves.merge(mounts.pinned);
  for (const auto& step : aside) {
    if (mounts.redundant.contains(fold(step.from)) && run.held_moves.contains(step.from))
      run.verified_retirements.emplace(step.to, step.sha256);
  }
  if (!transact(run, std::move(next), steps, tx, "apply")) return;
  run.report.outcome = "deployed";
  run.report.generation = tx;
  list_packages(run.report, records);
  append(run.report.changes, changes);
  append(run.report.notes, notes);
  if (run.taken_back_files) {
    run.report.notes.push_back(std::to_string(run.taken_back_files) + " files (" + std::to_string(run.taken_back_bytes) +
                               " bytes) moved back from the rollback copy instead of unpacked again");
  }
  finish(run);
  mounts.publish(run);
}

std::uint64_t next_transaction(Run& run) {
  auto tx = run.journal.next;
  while (fs::stat(run.at(std::string(kStaging) + "/" + std::to_string(tx))).exists) {
    if (tx >= static_cast<std::uint64_t>(INT64_MAX) - 1) throw fs::Error("staging numbers exhausted", 0);
    ++tx;
  }
  if (run.staging_blocked || tx != run.journal.next)
    run.note("Earlier staging is still occupied. A fresh staging location is available at staging/" + std::to_string(tx));
  return tx;
}

// --- rollback, uninstall, recover -----------------------------------------------------------------

struct RollbackRoots {
  const std::map<std::string, const File*>& target;
  const std::map<std::string, const File*>& current;
  const std::set<std::string>& freed;  // current-owned bytes rollback already verified before moving them aside
  std::set<std::string> keep;           // an exact physical match can stay where it is
  std::set<std::string> redundant;      // a restored direct reader can supply those bytes again
};

// Only the files we actually deploy are in the schema-1 journal. A rollback can therefore
// need bytes from a Workshop archive. Rediscover it subject to the current subscription policy,
// require the exact old manifest, and never open an arbitrary path from the journal.
bool restore_enhancements(Run& run, const Generation& cur, Generation& target, RollbackRoots& roots,
                          std::vector<Step>& restore, std::vector<Change>& changes) {
  const bool capable = enhancements::supported(target);
  if (!capable && !enhancements::supported(cur)) return true;

  std::vector<const journal::Package*> check;
  for (const auto& p : target.packages) {
    if (!enhancements::rollback_candidate(p)) continue;
    // A generation without the capability can have lost only files that the next generation
    // could still read from the very same package. All other physical rollback copies were kept.
    if (!capable && std::none_of(cur.packages.begin(), cur.packages.end(), [&](const auto& current) {
          return current.id == p.id && current.manifest_sha256 == p.manifest_sha256 && current.source == "workshop";
        })) continue;
    check.push_back(&p);
  }
  if (check.empty()) return true;
  fs::refuse_links(run.root, config::kConfigPath);
  auto config = config::load(run.root);
  auto env = config.workshop.empty() ? discovery::environment_in_library(run.root) : discovery::environment_for(run.root);
  env.deployed_workshop = startup::workshop_items(run.journal.previous);
  discovery::read_account(config, env, env.deployed_workshop);
  // A player may have since allowlisted a pack. Recheck its narrower, content-only
  // authorization before restoring any formerly mounted bytes. An allowlist entry
  // alone never gives a missing archive a trusted source, and its files stay loose.
  std::set<std::string> explicit_items;
  for (const auto* p : check) {
    const auto id = workshop_item(*p);
    if (std::erase(config.workshop, id)) explicit_items.insert(id);
  }
  const auto loader = manifest::parse_version(nl::version());
  if (!loader) return refuse(run, "invalid loader version during rollback");
  const auto plan = planner::make_plan(planner::consider(discovery::discover(config, env)), config, *loader);

  struct Restore {
    const package::Package* package;
    std::vector<std::string> files;
  };
  enhancements::Registry verified(false);
  std::vector<Restore> needed;
  std::uint64_t bytes = 0;
  for (const auto* prior : check) {
    const auto id = workshop_item(*prior);
    const bool direct = capable && !explicit_items.contains(id);
    const auto found = std::find_if(plan.decisions.begin(), plan.decisions.end(), [&](const auto& d) {
      const auto& c = d.item.candidate;
      return d.active && c.source == discovery::Source::workshop && c.content_only && c.label == id &&
             c.shared_subscription == true && d.item.package && d.item.package->manifest.id == prior->id &&
             d.item.package->manifest_sha256 == prior->manifest_sha256;
    });
    if (found == plan.decisions.end()) {
      // A Lua-only, explicitly allowlisted or compressed pack can roll back from
      // physical files alone. A receipt never grants permission to read an archive.
      if (!enhancements::needs_archive(run.root, *prior, target)) continue;
      return refuse(run, "Cannot verify the rollback archive for " + prior->id +
                         ". Restore its exact subscribed Workshop version or run apply to use the installed version.");
    }
    const auto& pkg = *found->item.package;
    const bool same_archive = std::any_of(cur.packages.begin(), cur.packages.end(), [&](const auto& p) {
      return p.id == prior->id && p.manifest_sha256 == prior->manifest_sha256 && p.source == "workshop" && workshop_item(p) == id;
    });
    Restore job{&pkg, {}};
    for (const auto& [file, info] : pkg.manifest.files) {
      if (!info.size || !paths::within(file, "native/root")) continue;
      const std::string path = file.substr(kRootPrefix.size());
      const auto key = fold(path);
      if (roots.target.contains(key) || !enhancements::mount_path(path)) continue;
      if (std::none_of(pkg.manifest.root_files.begin(), pkg.manifest.root_files.end(), [&](const auto& declaration) {
            return declaration.policy == manifest::Policy::replace_owned && paths::within(path, declaration.path);
          })) continue;
      // A matching manifest alone says nothing about the current archive's byte
      // ranges. A legacy target checks the complete stream while rehydrating below.
      if (direct && (!enhancements::eligible(*found, path) || !enhancements::direct_shape(*found, path)))
        return refuse(run, "The rollback archive cannot supply " + path + " directly; restore the complete Workshop archive first.");
      run.refuse_links(path);
      if (!roots.freed.contains(key) && run.stat(path).exists)
        return refuse(run, path + " blocks restoration of a Workshop enhancement; keep the file safe before rolling back");
      if (same_archive && roots.freed.contains(key)) {
        const auto* current = roots.current.at(key);
        if (current->package == prior->id && current->sha256 == info.sha256) {
          if (!direct) {
            roots.keep.insert(key);
            target.files.push_back(*current);
            continue;
          }
          // Returning to direct mode after a legacy rollback must free the rehydrated copy.
          roots.redundant.insert(key);
        }
      }
      job.files.push_back(path);
      if (!direct) {
        bytes = add_size(bytes, info.size);
        changes.push_back({"restore", path});
      }
    }
    if (job.files.empty()) continue;
    if (direct) {
      verified.add(*found, job.files, run.root, run.dry_run);
    } else {
      needed.push_back(std::move(job));
    }
  }
  if (needed.empty()) return true;
  run.note("Rollback needs " + std::to_string(bytes) + " bytes from Workshop enhancements as loose files");
  if (run.dry_run) return true;
  ensure_space(run, run.disk.space(run.root), bytes);
  for (std::size_t i = 0; i < needed.size(); ++i) {
    const auto& job = needed[i];
    std::map<std::string, std::string> targets;
    std::set<std::string> wanted;
    for (const auto& path : job.files) {
      const auto key = fold(std::string(kRootPrefix) + path);
      targets.emplace(key, staging_base(target.number, i) + "/root/" + path);
      wanted.insert(key);
    }
    StagedFiles staged;
    StagingSink sink(run, job.package->manifest, targets, staged);
    job.package->contents->extract(wanted, sink);
    for (const auto& path : job.files) {
      const auto& f = staged.at(fold(std::string(kRootPrefix) + path));
      target.files.push_back({path, job.package->manifest.id, f.sha256, f.size, f.mtime, false});
      restore.push_back({Step::Op::move, f.from, path, f.sha256});
      run.report.unpacked_bytes += f.size;
    }
  }
  return true;
}

void roll_back(Run& run) {
  Lock lock;
  if (!begin(run, lock)) {
    if (run.report.outcome == "unchanged") refuse(run, "nothing has been deployed here, so there is nothing to roll back to");
    return;
  }
  run.use_listings();  // its checks only read, until the transaction
  const Journal& j = run.journal;
  if (!j.previous) {
    refuse(run, "there is no previous generation to roll back to");
    return;
  }
  const Generation none;
  const Generation& prev = *j.previous;
  const Generation& cur = j.current ? *j.current : none;
  const std::uint64_t tx = next_transaction(run);
  const std::string backup = std::string(kBackup) + "/" + std::to_string(tx);

  index_private_names(run, cur);
  index_private_names(run, prev);
  for (const File& f : prev.files) {
    if (!is_payload(f.path)) continue;
    const auto owners = std::count_if(prev.packages.begin(), prev.packages.end(), [&](const auto& p) {
      return private_folder(p) && p.id == f.package && f.path.size() > p.payload.size() && paths::within(f.path, p.payload);
    });
    if (owners != 1 || f.adopted) {
      refuse(run, f.path + " is not owned by exactly one matching private payload. Cannot roll back.");
      return;
    }
  }
  for (const auto& p : prev.packages) {
    if (p.payload.empty()) continue;
    try {
      const auto files = files_in(prev, p.payload);
      if (!exact_folder(run, p, files, run.listings)) {
        refuse(run, p.payload + " has missing, extra or unsafe entries; cannot restore the previous generation");
        return;
      }
      for (const File* f : files) {
        if (!check_payload(run, *f, true)) {
          refuse(run, f->path + " is missing or changed, so the previous generation cannot be restored");
          return;
        }
      }
    } catch (const fs::Error& e) {
      refuse(run, "cannot verify the previous generation's private payload: " + std::string(e.what()));
      return;
    }
  }
  std::map<std::string, const File*> prev_roots;
  std::map<std::string, const File*> cur_roots;
  for (const File& f : prev.files) {
    if (!is_payload(f.path)) prev_roots.emplace(fold(f.path), &f);
  }
  for (const File& f : cur.files) {
    if (!is_payload(f.path)) cur_roots.emplace(fold(f.path), &f);
  }

  std::map<std::string, std::string> make;
  const auto parents_of = [&](std::string_view file) {
    for (const std::string& dir : ancestors(file)) {
      if (!make.count(fold(dir)) && !run.stat(dir).exists) make.emplace(fold(dir), dir);
    }
  };
  std::vector<Step> aside;
  std::vector<Step> restore;
  std::vector<Change> changes;
  std::set<std::string> left;
  std::set<std::string> freed;
  // Current root files the previous generation does not have in the same version: moved aside.
  for (const auto& [key, mine] : cur_roots) {
    const auto theirs = prev_roots.find(key);
    if (theirs != prev_roots.end() && theirs->second->sha256 == mine->sha256) continue;  // the same in both
    if (mine->adopted) continue;  // not the loader's: stays where it is
    if (through_link(run, mine->path)) {
      refuse(run, mine->path + ": its path now passes through a link, so the rollback does not move it");
      return;
    }
    if (!unchanged(run, mine->path, *mine, true)) {
      if (run.stat(mine->path).exists) run.note(mine->path + ": left in place; it changed after the loader placed it");
      left.insert(key);
      continue;
    }
    const std::string to = backup + "/" + mine->path;
    aside.push_back({Step::Op::move, mine->path, to, mine->sha256});
    freed.insert(key);
    if (theirs == prev_roots.end()) changes.push_back({"remove", mine->path});
  }
  // Previous root files that are not in place: brought back from where the current generation put them.
  for (const auto& [key, theirs] : prev_roots) {
    const auto mine = cur_roots.find(key);
    if (mine != cur_roots.end() && mine->second->sha256 == theirs->sha256) {
      // The same file in both generations stays where it is, and the restored generation records it
      // as placed: it has to be there as placed. No copy of it is kept anywhere (NLCORE-04).
      if (!theirs->adopted && !mine->second->adopted &&
          (through_link(run, theirs->path) || !unchanged(run, theirs->path, *mine->second, true))) {
        refuse(run, theirs->path + " is missing or changed, so the previous generation cannot be restored as it was; "
                                   "apply puts the package's copy back, then roll back");
        return;
      }
      continue;  // in place
    }
    if (theirs->adopted) continue;  // not the loader's; checked below
    const std::string from = j.previous_backup.empty() ? std::string() : j.previous_backup + "/" + theirs->path;
    if (!from.empty() && (through_link(run, from) || through_link(run, theirs->path))) {
      refuse(run, theirs->path + ": its path, or its kept copy's, now passes through a link, so the rollback does not restore it");
      return;
    }
    if (from.empty() || !unchanged(run, from, *theirs, true)) {
      refuse(run, "the kept copy of " + theirs->path + " is missing or changed, so the previous generation cannot be restored");
      return;
    }
    if (run.stat(theirs->path).exists && !freed.count(key)) {
      refuse(run, theirs->path + " is in the way: it changed, or the loader did not place it");
      return;
    }
    parents_of(theirs->path);
    restore.push_back({Step::Op::move, from, theirs->path, theirs->sha256});
    changes.push_back({mine != cur_roots.end() ? "replace" : "restore", theirs->path});
  }

  Generation target = prev;
  target.number = tx;
  // A file the previous generation adopted that the current one placed itself (it had gone, and
  // the loader put it back) belongs to the loader now: restored as the loader's, not as adopted.
  for (File& f : target.files) {
    if (!f.adopted) continue;
    const auto placed = cur_roots.find(fold(f.path));
    if (placed != cur_roots.end() && !placed->second->adopted && placed->second->sha256 == f.sha256) {
      const std::string package = f.package;
      f = *placed->second;
      f.package = package;
    }
  }
  std::erase_if(target.files, [&](const File& f) {
    if (!f.adopted || unchanged(run, f.path, f, false)) return false;
    run.note(f.path + ": no longer there as it was; the restored generation does without it");
    return true;
  });
  const auto restored = restore.size();
  RollbackRoots roots{prev_roots, cur_roots, freed, {}, {}};
  if (!restore_enhancements(run, cur, target, roots, restore, changes)) return;
  if (!roots.keep.empty()) {
    std::erase_if(aside, [&](const Step& step) { return roots.keep.contains(fold(step.from)); });
    std::erase_if(changes, [&](const Change& change) { return change.action == "remove" && roots.keep.contains(fold(change.path)); });
  }
  for (const auto& step : aside) parents_of(step.to);
  for (std::size_t i = restored; i < restore.size(); ++i) parents_of(restore[i].to);
  std::vector<Step> steps;
  for (const auto& dir : make) steps.push_back({Step::Op::make_dir, "", dir.second, ""});
  append(steps, aside);
  append(steps, restore);
  const std::vector<journal::Package> packages = target.packages;
  if (run.dry_run) {
    run.report.outcome = "planned";
    run.report.generation = cur.number;
    list_packages(run.report, packages);
    append(run.report.changes, changes);
    return;
  }

  Journal next = j;
  next.loader = std::string(nl::version());
  next.next = tx + 1;
  next.current = std::move(target);
  if (j.current) {
    Generation kept = cur;
    std::erase_if(kept.files, [&](const File& f) {
      const auto key = fold(f.path);
      return left.contains(key) || roots.redundant.contains(key);
    });
    next.previous = std::move(kept);
  } else {
    next.previous.reset();
  }
  next.previous_backup = aside.empty() ? std::string() : backup;
  next.hold = package_set(cur.packages);
  next.pending.reset();
  for (const auto& dir : make) add_dir(next.dirs, dir.second);
  sort_dirs(next.dirs);
  append(next.retired, retired_after(j, steps, next, left));

  if (!transact(run, std::move(next), steps, tx, "rollback")) return;
  run.report.outcome = "rolled-back";
  run.report.generation = tx;
  list_packages(run.report, packages);
  append(run.report.changes, changes);
  finish(run);
}

void remove_all(Run& run) {
  Lock lock;
  if (!begin(run, lock)) return;
  const bool had_journal = fs::stat(run.at(journal::kPath)).exists;
  Journal next;
  next.loader = std::string(nl::version());
  next.next = run.journal.next;
  for (const auto& entry : locations(run.journal)) next.retired.push_back(entry.second);
  // So do the files an earlier run could not delete yet (read-only, or open in another program): the
  // journal goes only once nothing it lists is left, else they would stay in the game (NLCORE-01).
  for (const File& f : run.journal.retired) {
    if (std::none_of(next.retired.begin(), next.retired.end(), [&](const File& r) { return fold(r.path) == fold(f.path); })) {
      next.retired.push_back(f);
    }
  }
  next.originals = run.journal.originals;  // put back once the loader's copies are deleted (ADR 0035)
  next.dirs = run.journal.dirs;
  if (run.journal.current) {
    for (const File& f : run.journal.current->files) {
      if (f.adopted) run.note(f.path + ": left in place; it was there before the loader");
    }
  }
  if (run.dry_run) {
    for (const File& f : next.retired) run.report.changes.push_back({"delete", f.path});
    for (const File& o : next.originals) run.report.changes.push_back({"restore-original", o.path});
    run.report.outcome = "planned";
    return;
  }
  if (had_journal) {
    journal::save(run.disk, run.root, next);  // the commit: from here on, everything waits to be deleted
    enhancements::retire_metadata(run.root, run.journal, next);
    run.journal = std::move(next);
  }
  try {
    // The journal goes last, and only once nothing it lists is left to delete: until then it is
    // what lets the next run finish the job.
    if (had_journal && !collect(run)) {
      run.note("not everything could be deleted yet; run uninstall again to finish");
    } else {
      if (had_journal) {
        for (const File& o : run.journal.originals) {
          run.note(o.path + ": its original is left at " + std::string(journal::kOriginals) + "/" + o.path +
                   "; put it back by hand");
        }
        for (const std::string& dir : run.journal.dirs) run.note(dir + ": folder kept; it holds files the loader did not place");
        run.disk.remove_file(run.at(journal::kPath));
      }
      lock.release();
      if (fs::stat(run.at(kLock)).exists) run.disk.remove_file(run.at(kLock));
    }
  } catch (const std::exception& e) {
    run.note(std::string("clean-up stopped (") + e.what() + "); run uninstall again to finish it");
  }
  run.report.outcome = had_journal ? "removed" : "unchanged";
}

void recover_only(Run& run) {
  Lock lock;
  if (!begin(run, lock)) return;
  run.report.outcome = run.report.recovered ? "recovered" : "unchanged";
  if (run.journal.current) {
    run.report.generation = run.journal.current->number;
    list_packages(run.report, run.journal.current->packages);
  }
}

// Revalidate only evidence discovered by this run against the generation actually selected.
void check_last_good(Run& run) {
  if (!run.report.ok() && run.journal.current) {
    run.report.generation = run.journal.current->number;
    list_packages(run.report, run.journal.current->packages);
  }
  if (!run.journal.current || (run.damaged.empty() && run.unsafe_folders.empty())) return;
  const auto& gen = *run.journal.current;
  for (const File& f : gen.files) {
    if (!is_payload(f.path) || !run.damaged.contains({f.package, f.sha256})) continue;
    try {
      fs::refuse_links(run.root, f.path);
      fs::StableFile file(run.at(f.path));
      if (placed(file.info(), f) && file.hash().sha256 == f.sha256) continue;
    } catch (const fs::Error&) { }
    run.report.activation_error = "Cannot activate the selected generation: unrepaired private file " + f.path;
    return;
  }
  for (const auto& p : gen.packages) {
    if (!run.unsafe_folders.contains(p.payload)) continue;
    try {
      if (exact_folder(run, p, files_in(gen, p.payload), run.listings)) continue;
    } catch (const fs::Error&) { }
    run.report.activation_error = "Cannot activate the selected generation: unverified private directory " + p.payload;
    return;
  }
}

// Runs a command; anything that goes wrong (other than an invalid journal) becomes a failed report.
template <class Body>
Report guarded(Run& run, Body&& body) {
  const std::uint64_t hashed_before = fs::hashed_bytes();
  try {
    body();
  } catch (const journal::Error&) {
    throw;
  } catch (const std::exception& e) {
    run.report.outcome = "failed";
    run.report.error = e.what();
    record_space_error(run, e);
  }
  check_last_good(run);
  if (!run.report.activation_error.empty()) run.note(run.report.activation_error);
  if (!run.listings.fallback_note().empty()) run.note(run.listings.fallback_note());
  run.report.operations = run.disk.operations();
  run.report.verified_bytes = fs::hashed_bytes() - hashed_before;
  return std::move(run.report);
}

}  // namespace

Report apply(const std::filesystem::path& root, std::vector<planner::Considered> considered, const config::Config& config,
             const manifest::Version& loader, const Options& options) {
  Run run(root, options, "apply");
  return guarded(run, [&] {
    // A rollback's hold is compared with the plan as it stands, before any package is re-planned as
    // broken: a package that cannot be deployed must not turn a held set into one that is deployed.
    const planner::Plan first = planner::make_plan(considered, config, loader);
    // Creating the lock or recovering an interrupted write can itself encounter a full volume.
    run.staging_space.installing_runtime = first.runtime() != nullptr;
    Lock lock;
    if (!begin(run, lock)) return;
    const auto held = [&](const planner::Plan& plan) {
      run.report.outcome = "held";
      if (run.journal.current) {
        run.report.generation = run.journal.current->number;
        list_packages(run.report, run.journal.current->packages);
      }
      run.note("held after a rollback: the packages it rolled back from are not deployed again while the plan names them");
      report_skipped(run.report, plan);
    };
    bool release_hold = false, withdraw_only = false;
    if (run.journal.hold) {
      if (plan_set(first) == *run.journal.hold) {
        // A withdrawal never deploys the plan a rollback held away from: the hold stays, the withdrawn
        // packages leave and every other current package is carried as it is (ADR 0313).
        withdraw_only = run.journal.current && !startup::withdrawn_packages(*run.journal.current, first).empty();
        if (!withdraw_only) {
          held(first);
          return;
        }
      } else {
        release_hold = true;
      }
    }
    if (run.journal.current) index_private_names(run, *run.journal.current);
    if (run.journal.previous) index_private_names(run, *run.journal.previous);
    const auto tx = next_transaction(run);
    StagedByPackage staged;  // kept across planning passes
    std::set<std::string> noted;  // each note of the carry decision once, whatever the planning passes
    const auto note_once = [&](const std::string& text) {
      if (noted.insert(text).second) run.note(text);
    };
    for (;;) {
      const planner::Plan plan = planner::make_plan(considered, config, loader);
      std::set<std::string> carried;
      if (withdraw_only) {
        const auto withdrawn = startup::withdrawn_packages(*run.journal.current, plan);
        if (withdrawn.empty()) {
          held(plan);
          return;
        }
        for (const journal::Package& p : run.journal.current->packages)
          if (!withdrawn.count(p.id)) carried.insert(p.id);
        note_once("held after a rollback: only the withdrawn packages are removed, the others stay as the rollback left them");
        try {
          deploy_plan(run, plan, tx, staged, false, carried, true);
          report_skipped(run.report, plan);
          return;
        } catch (const Broken&) {
          // Nothing of the plan is deployed, so no package of it can be broken; stay held.
          held(plan);
          return;
        }
      }
      if (options.keep_last_good && run.journal.current) {
        const auto reason = startup::keep_last_good_reason(*run.journal.current, plan);
        // A withdrawal by the user is not kept waiting for another package's source: that package is
        // carried forward unchanged and the rest deploys (ADR 0313), unless the plan would touch it.
        if (reason && !startup::withdrawn_packages(*run.journal.current, plan).empty()) {
          carried = startup::carried_forward(*run.journal.current, plan);
          if (const auto why = carry_conflict(*run.journal.current, plan, carried)) {
            note_once("the withdrawal waits for the next start: " + *why);
            carried.clear();
          } else {
            note_once(*reason + "; carried forward while a withdrawn package is removed");
          }
        }
        if (reason && carried.empty()) {
          run.report.outcome = "kept";
          run.report.generation = run.journal.current->number;
          list_packages(run.report, run.journal.current->packages);
          run.note(*reason);
          report_skipped(run.report, plan);
          if (!staged.empty()) finish(run);  // discard only this run's staged material; current stays intact
          return;
        }
      }
      try {
        deploy_plan(run, plan, tx, staged, release_hold, carried);
        report_skipped(run.report, plan);
        return;
      } catch (const Broken& broken) {
        considered[broken.index].problem = "cannot be deployed: " + broken.reason;
      }
    }
  });
}

Report rollback(const std::filesystem::path& root, const Options& options) {
  Run run(root, options, "rollback");
  return guarded(run, [&] { roll_back(run); });
}

Report uninstall(const std::filesystem::path& root, const Options& options) {
  Run run(root, options, "uninstall");
  return guarded(run, [&] {
    remove_all(run);
    if (!run.dry_run && run.report.ok()) {
      try { nl::status::remove(run.disk, root); }
      catch (const fs::Error& error) { run.note(std::string("status cleanup: ") + error.what()); }
    }
  });
}

Report recover(const std::filesystem::path& root, const Options& options) {
  Run run(root, options, "recover");
  return guarded(run, [&] { recover_only(run); });
}

Status status(const std::filesystem::path& root, bool hashes) {
  Status s;
  s.journal = journal::load(root);
  if (!s.journal || !s.journal->current) return s;
  // Root files from their folders' listings, payload files from Windows (ADR 0312, Run::stat).
  fs::Listings listings(root);
  for (const File& f : s.journal->current->files) {
    const Path file = fs::join(root, f.path);
    try {
      const bool direct = hashes || is_payload(f.path);
      if (direct) fs::refuse_links(root, f.path);
      else listings.refuse_links(f.path);
      const fs::Stat now = direct ? fs::stat(file) : listings.stat(f.path);
      if (!now.exists) {
        s.drift.push_back({f.path, "missing"});
      } else if (now.directory || now.link) {
        s.drift.push_back({f.path, "changed"});
      } else if (hashes) {
        const auto h = fs::hash_file(file);
        if (h.sha256 != f.sha256 || h.size != f.size || (is_payload(f.path) && !placed(now, f)))
          s.drift.push_back({f.path, "changed"});
      } else if (is_payload(f.path) ? !placed(now, f) : !unchanged(file, now, f, false)) {
        s.drift.push_back({f.path, "changed"});
      }
    } catch (const fs::Error& e) {
      s.drift.push_back({f.path, e.code() ? "unreadable" : "changed"});
    }
  }
  if (hashes) {
    for (const auto& p : s.journal->current->packages) {
      if (p.payload.empty()) continue;
      Inventory dirs;
      if (!expected_children(p, files_in(*s.journal->current, p.payload), dirs)) {
        s.drift.push_back({p.payload, "invalid inventory"});
        continue;
      }
      for (const auto& [dir, expected] : dirs) {
        try {
          fs::refuse_links(root, dir);
          const auto path = fs::join(root, dir);
          if (!fs::stat(path).directory) continue;  // the file checks already reported the missing paths
          std::set<std::string> seen;
          fs::visit(path, [&](const fs::Item& entry) {
            const auto name = fs::utf8(entry.name);
            const auto key = fold(name);
            if (expected.contains(key) && seen.insert(key).second) return true;
            s.drift.push_back({dir + "/" + name, "unexpected"});
            return true;  // the explicit status audit reports every extra; promotion stops on the first
          });
        } catch (const std::system_error&) {
          s.drift.push_back({dir, "unreadable name"});
        } catch (const fs::Error&) {
          s.drift.push_back({dir, "unreadable inventory"});
        }
      }
    }
  }
  return s;
}

}  // namespace nl::deploy
