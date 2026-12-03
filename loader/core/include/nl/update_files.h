#pragma once
#include "nl/loader_update.h"
#include "nl/fs.h"
#include <memory>
#include <stdexcept>

namespace nl::update {
inline constexpr std::string_view base = "native-loader/updates/",
                                  receipt_path = "native-loader/bootstrap-install.json";
inline constexpr std::string_view journal_path = "native-loader/updates/journal.json",
                                  history_path = "native-loader/updates/history.json",
                                  // A journal that reached committed, rolled_back or cancelled, or was set aside
                                  // because the files are no longer this update's. No start reads it; the next
                                  // consent (its one kept backup) and the repair command do.
                                  retired_path = "native-loader/updates/last-journal.json";
inline constexpr std::size_t symbol_cap = 256u * 1024 * 1024;
struct Store {
  virtual ~Store() = default;
  virtual std::optional<std::string> read(std::string_view path, std::size_t cap) = 0;
  virtual std::string digest(std::string_view path, std::size_t cap) = 0;  // empty only for absence
  virtual void write(std::string_view path, std::string_view bytes) = 0;   // atomic durable metadata
  // Preserve from, verify its contents, replace to only if its digest still equals before.
  // An empty after removes the checked file. An empty before requires an unused destination.
  virtual void place(std::string_view from, std::string_view to, const std::string& before, const std::string& after,
                     std::size_t cap) = 0;
};
// The update reached a state in which nothing was replaced: it waits again (or is cancelled after max_tries).
struct Deferred : std::runtime_error {
  using std::runtime_error::runtime_error;
};
class WindowsStore final : public Store {
 public:
  // Only the folders below the game root are pinned and must be ordinary directories; how the root itself is
  // reached (a junction to another drive, a linked Steam library) is not the updater's business.
  explicit WindowsStore(fs::Path root) : root_(std::move(root)) {}
  // Names of the ordinary files and folders (with a trailing '/') directly in `folder`; links are left out.
  std::vector<std::string> list(std::string_view folder);
  void remove_folder(std::string_view folder) noexcept;  // only an empty, ordinary folder
  std::optional<std::string> read(std::string_view path, std::size_t cap) override;
  std::string digest(std::string_view path, std::size_t cap) override;
  void write(std::string_view path, std::string_view bytes) override;
  void place(std::string_view from, std::string_view to, const std::string& before, const std::string& after,
             std::size_t cap) override;

 private:
  fs::Path root_;
};
// Pins the ordinary parent directories and file. A sharing conflict returns an empty lease.
class Lease {
 public:
  Lease(const fs::Path&, std::string_view path, bool shared, bool create = false);
  ~Lease();
  explicit operator bool() const;
  void* handle() const;

 private:
  struct Data;
  std::unique_ptr<Data> data_;
};
std::string installed(std::size_t i, bool pdb = false);
std::string stage(const Consent&);
std::string backup(const Journal&);
Pair installed_pair(Store&, bool symbols = false);
History load_history(Store&);
std::optional<Journal> load_journal(Store&);
std::optional<Journal> load_retired(Store&);
void retire(Store&, const Journal&);  // writes it as last-journal.json, then removes journal.json
void remove_checked(Store&, std::string_view path, std::size_t cap);  // a file that is there, removed by its digest
void save(Store&, const Journal&);
void save(Store&, const History&);
void stage_file(Store&, const Record&, std::size_t index, std::string_view bytes);
Journal prepare_consent(Store&, const Record&, std::string_view record, std::string_view signature, std::string now,
                        const std::string& running_hash, bool deliberate = false,
                        std::string_view source = github_source);
void back_up(Store&, const Journal&);  // copies the old files aside; repeatable, needs no game lock
// Under the game, deployment and state locks only. A failure that replaced nothing puts the journal back to
// pending (one more try) and throws Deferred.
void swap(Store&, Journal&);
// From swapping: puts the old files back and the journal to pending (one more try). From trial, committed or
// restoring: restores the old files and receipt and ends at rolled_back. Converges after an interruption.
void undo(Store&, Journal&, History&);
void back_to_pending(Store&, Journal&);  // one more try, or cancelled after max_tries
}  // namespace nl::update
