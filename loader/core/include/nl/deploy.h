#pragma once
// The deployer (M3, docs/decisions/0007-transactional-deployment.md): turns a plan into files on disk
// as one transaction, with a journal that lets it verify, roll back and remove exactly what it placed.
// nlctl runs it outside the game; from M4 the bootstrap runs it in its start-up step.
//
// Every write locks native-loader\lock, defers for this folder's game or an unidentified game, undoes
// a transaction an earlier run left unfinished, and finishes pending clean-up before its own work.

#include "nl/config.h"
#include "nl/fs.h"
#include "nl/journal.h"
#include "nl/manifest.h"
#include "nl/planner.h"

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace nl::enhancements {
class Registry;
}

namespace nl::legacy {
struct Catalog;
}

namespace nl::deploy {

// What a deployment is doing, for the loading window the bootstrap shows at start-up (loader 0.16.0,
// ADR 0128). The deployer only stores to it and another thread reads it: relaxed atomics are enough
// for a display. The bootstrap owns the phases before and after the deployer's own.
struct Progress {
  enum Phase : std::uint32_t { idle = 0, checking = 1, unpacking = 2, placing = 3, starting = 4, verifying = 5 };
  std::atomic<std::uint32_t> phase{idle};
  std::atomic<std::uint64_t> total{0};  // bytes to check or unpack in the current phase
  std::atomic<std::uint64_t> done{0};   // bytes checked or unpacked in this phase
};

struct Options {
  fs::FileSystem* filesystem = nullptr;  // where changes go; default fs::win32()
  bool dry_run = false;                  // work out and report the changes, make none
  bool allow_running_game = false;       // test/explicit caller override; skips every process check
  std::uint32_t exclude_process_id = 0;  // M4 ignores only itself, preserving the second-instance check
  bool keep_last_good = false;           // M4 only: an unusable still-allowlisted source cannot remove/replace current
  std::optional<std::filesystem::path> legacy_source;  // optional hash-verified stock recovery root
  const legacy::Catalog* legacy_catalog = nullptr;     // tests: synthetic stock identities; default the built-in one
  Progress* progress = nullptr;                        // start-up: what the run is doing, for the loading window
};

struct Change {
  std::string action;  // add, replace, remove, adopt, restore, payload, delete
  std::string path;    // relative to the game root
};

struct Skipped {
  std::string package;  // source and label, as nlctl plan shows them
  std::string reason;
};

// Exact staging figures for the first-install window. The error string remains the interface
// to the installed companion. A mid-write failure may have no trustworthy restart shortfall.
struct SpaceFailure {
  bool installing_runtime = false;
  unsigned long windows_error = 0;  // 0 for the preflight refusal
  std::optional<std::uint64_t> staging, available;
  std::uint64_t reserve = 0;
  std::optional<std::uint64_t> capacity = {};
  bool runtime_too_large = false;  // retained when the runtime is skipped and other packages can deploy
};

struct Report {
  enum class BlockedBy { none, running_game, deployer_lock };
  std::string action;   // apply, rollback, uninstall or recover
  // deployed, unchanged, held, planned (dry run), rolled-back, removed, recovered; failed or refused
  // when nothing was changed (a failed transaction is undone before the report is returned).
  std::string outcome;
  std::uint64_t generation = 0;       // the current generation afterwards; 0 if none
  bool recovered = false;             // an interrupted transaction was undone first
  std::vector<std::string> packages;  // deployed afterwards (dry run: would be), "id version"
  std::vector<Skipped> skipped;       // allowlisted packages that are not deployed, and why
  std::vector<Change> changes;        // what was done (dry run: would be done)
  std::vector<std::string> notes;     // files left alone, and why
  std::string error;                  // why it failed or was refused
  std::string activation_error;       // this start found damage in the generation still selected
  std::uint64_t operations = 0;       // file-system changes made; 0 means nothing was written
  // What else the command cost (ADR 0392): bytes it read back from files on disk to check their
  // SHA-256, and bytes it unpacked from packages into staging.
  std::uint64_t verified_bytes = 0;
  std::uint64_t unpacked_bytes = 0;
  BlockedBy blocked_by = BlockedBy::none;
  std::optional<SpaceFailure> space_failure;
  // This run withdrew packages instead of keeping the generation (ADR 0313): other packages were
  // carried forward, or a rollback hold stayed and only the withdrawn packages were removed. A
  // failure of such a run leaves the generation start-up would otherwise have kept.
  bool carried = false;
  // The current plan's validated archive views. Process-local only, absent on failed or held starts.
  std::shared_ptr<enhancements::Registry> mounts;
  bool ok() const { return outcome != "failed" && outcome != "refused"; }
};

// Deploys the active packages of the plan made from `considered`. A package whose files fail their
// checks, or whose target is a folder or a link, is re-planned as broken, so a lower-precedence copy
// can take over (ADR 0006). A file in a package's way is kept aside and put back later (ADR 0035).
// Throws journal::Error if state.json is invalid.
Report apply(const std::filesystem::path& root, std::vector<planner::Considered> considered, const config::Config& config,
             const manifest::Version& loader, const Options& options = {});

// Returns to the previous generation, then holds it: apply leaves it in place until the set of
// packages changes again. Rolling back twice returns to where it started.
Report rollback(const std::filesystem::path& root, const Options& options = {});

// Removes every file and folder the loader placed and its journal, and puts back the originals it
// kept (ADR 0035). Files changed since they were placed stay and are reported. config.json, the
// bootstrap and its logs are not touched.
Report uninstall(const std::filesystem::path& root, const Options& options = {});

// Only undoes an interrupted transaction and finishes pending clean-up.
Report recover(const std::filesystem::path& root, const Options& options = {});

struct Drift {
  std::string path;
  std::string problem;  // missing, changed, unreadable, unexpected, or a private inventory error
};

struct Status {
  std::optional<journal::Journal> journal;  // nullopt: nothing deployed
  std::vector<Drift> drift;                 // current generation's files that are not as placed
};

// Compares the current generation with disk. Private activation files require their recorded
// size and time. With `hashes`, also hash every readable regular file and check private folders
// for unexpected entries. Differences accumulate in drift. An invalid journal throws journal::Error.
Status status(const std::filesystem::path& root, bool hashes);

}  // namespace nl::deploy
