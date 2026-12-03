#pragma once
#include "nl/loader_update.h"
#include "nl/fs.h"

namespace nl::update {
inline constexpr std::string_view base = "native-loader/updates/",
                                  receipt_path = "native-loader/bootstrap-install.json";
inline constexpr std::string_view journal_path = "native-loader/updates/journal.json",
                                  history_path = "native-loader/updates/history.json";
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
class WindowsStore final : public Store {
 public:
  explicit WindowsStore(fs::Path root) : root_(std::move(root)) {}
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
void save(Store&, const Journal&);
void save(Store&, const History&);
void stage_file(Store&, const Record&, std::size_t index, std::string_view bytes);
Journal prepare_consent(Store&, const Record&, std::string_view record, std::string_view signature, std::string now,
                        const std::string& running_hash);
void swap(Store&, Journal&);            // called only under both locks, after offline and online authentication
void undo(Store&, Journal&, History&);  // converges even after an interrupted undo
}  // namespace nl::update
